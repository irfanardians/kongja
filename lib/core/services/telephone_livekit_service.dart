import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'call_audio.dart';
import 'media_permissions.dart';
import 'telephone_session_service.dart';
import '../l10n/app_language.dart';

enum TelephoneLiveKitConnectionState {
  idle,
  connecting,
  connected,
  reconnecting,
  disconnected,
  unsupported,
  failed,
}

enum TelephoneAudioOutputRoute { autoDevice, speaker }

class TelephoneLiveKitStatus {
  const TelephoneLiveKitStatus({
    required this.state,
    required this.roomId,
    required this.roomName,
    required this.participantIdentity,
    required this.remoteParticipantCount,
    required this.remoteAudioTrackCount,
    required this.microphoneEnabled,
    required this.speakerEnabled,
    required this.audioOutputRoute,
    required this.message,
  });

  const TelephoneLiveKitStatus.idle()
    : state = TelephoneLiveKitConnectionState.idle,
      roomId = '',
      roomName = '',
      participantIdentity = '',
      remoteParticipantCount = 0,
      remoteAudioTrackCount = 0,
      microphoneEnabled = false,
      speakerEnabled = false,
      audioOutputRoute = TelephoneAudioOutputRoute.autoDevice,
      message = '';

  final TelephoneLiveKitConnectionState state;
  final String roomId;
  final String roomName;
  final String participantIdentity;
  final int remoteParticipantCount;
  final int remoteAudioTrackCount;
  final bool microphoneEnabled;
  final bool speakerEnabled;
  final TelephoneAudioOutputRoute audioOutputRoute;
  final String message;

  bool get isConnected => state == TelephoneLiveKitConnectionState.connected;
  bool get isConnecting => state == TelephoneLiveKitConnectionState.connecting;

  String get label {
    switch (state) {
      case TelephoneLiveKitConnectionState.idle:
        return tr('Not connected', 'Belum terhubung');
      case TelephoneLiveKitConnectionState.connecting:
        return tr('Connecting audio', 'Menghubungkan audio');
      case TelephoneLiveKitConnectionState.connected:
        if (remoteParticipantCount <= 0) {
          return tr(
            'Waiting for the other person to join',
            'Menunggu lawan bicara bergabung',
          );
        }
        return remoteAudioTrackCount > 0
            ? tr('Audio connected', 'Audio terhubung')
            : tr(
                'Room connected, audio not in yet',
                'Ruang terhubung, audio belum masuk',
              );
      case TelephoneLiveKitConnectionState.reconnecting:
        return tr('Reconnecting audio', 'Menyambung ulang audio');
      case TelephoneLiveKitConnectionState.disconnected:
        return tr('Audio disconnected', 'Audio terputus');
      case TelephoneLiveKitConnectionState.unsupported:
        return tr('LiveKit is off', 'LiveKit nonaktif');
      case TelephoneLiveKitConnectionState.failed:
        return tr('Audio failed to connect', 'Audio gagal terhubung');
    }
  }

  TelephoneLiveKitStatus copyWith({
    TelephoneLiveKitConnectionState? state,
    String? roomId,
    String? roomName,
    String? participantIdentity,
    int? remoteParticipantCount,
    int? remoteAudioTrackCount,
    bool? microphoneEnabled,
    bool? speakerEnabled,
    TelephoneAudioOutputRoute? audioOutputRoute,
    String? message,
  }) {
    return TelephoneLiveKitStatus(
      state: state ?? this.state,
      roomId: roomId ?? this.roomId,
      roomName: roomName ?? this.roomName,
      participantIdentity: participantIdentity ?? this.participantIdentity,
      remoteParticipantCount:
          remoteParticipantCount ?? this.remoteParticipantCount,
      remoteAudioTrackCount:
          remoteAudioTrackCount ?? this.remoteAudioTrackCount,
      microphoneEnabled: microphoneEnabled ?? this.microphoneEnabled,
      speakerEnabled: speakerEnabled ?? this.speakerEnabled,
      audioOutputRoute: audioOutputRoute ?? this.audioOutputRoute,
      message: message ?? this.message,
    );
  }

  String get audioOutputLabel {
    switch (audioOutputRoute) {
      case TelephoneAudioOutputRoute.autoDevice:
        return tr('Auto device', 'Perangkat otomatis');
      case TelephoneAudioOutputRoute.speaker:
        return tr('Speaker', 'Pengeras suara');
    }
  }
}

class TelephoneLiveKitService {
  TelephoneLiveKitService._();

  static final TelephoneLiveKitService instance = TelephoneLiveKitService._();

  final StreamController<TelephoneLiveKitStatus> _statusController =
      StreamController<TelephoneLiveKitStatus>.broadcast();

  TelephoneLiveKitStatus _status = const TelephoneLiveKitStatus.idle();
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  Future<void>? _connectingTask;
  TelephoneAudioOutputRoute _preferredAudioOutputRoute =
      TelephoneAudioOutputRoute.autoDevice;

  /// What the user chose, kept while the audio is still connecting, so the
  /// buttons work at any time and the choice applies once connected.
  bool _wantMicrophone = true;
  CallAudioOutput _output = CallAudioOutput.earpiece;

  Stream<TelephoneLiveKitStatus> get statusStream => _statusController.stream;
  TelephoneLiveKitStatus get status => _status;
  bool get wantsMicrophone => _wantMicrophone;
  CallAudioOutput get audioOutput => _output;

  Future<void> ensureConnected(TelephoneSessionDetail session) {
    if (!ApiConfig.enableLiveKit || !session.liveKit.enabled) {
      _emit(
        const TelephoneLiveKitStatus.idle().copyWith(
          state: TelephoneLiveKitConnectionState.unsupported,
          roomId: '',
          message: tr(
            'The server has not enabled LiveKit for this session.',
            'Server belum mengaktifkan LiveKit untuk sesi ini.',
          ),
        ),
      );
      return Future.value();
    }

    if (_status.roomId == session.roomId &&
        (_status.isConnected || _status.isConnecting)) {
      return _connectingTask ?? Future.value();
    }

    final task = _connect(session);
    _connectingTask = task;
    return task.whenComplete(() {
      if (identical(_connectingTask, task)) {
        _connectingTask = null;
      }
    });
  }

  /// Mutes or unmutes. Works before the audio connects too.
  Future<void> toggleMicrophone() async {
    _wantMicrophone = !_wantMicrophone;
    final room = _room;
    if (room != null && _status.isConnected) {
      await room.localParticipant?.setMicrophoneEnabled(_wantMicrophone);
    }
    _emit(_status.copyWith(microphoneEnabled: _wantMicrophone, message: ''));
  }

  /// A tap switches between the speaker and the earpiece.
  Future<void> toggleSpeaker() => setOutput(
    _output == CallAudioOutput.speaker
        ? CallAudioOutput.earpiece
        : CallAudioOutput.speaker,
  );

  /// Sends the call audio to [output], now or once connected.
  Future<void> setOutput(CallAudioOutput output) async {
    _output = output;
    await setAudioOutputRoute(
      output == CallAudioOutput.speaker
          ? TelephoneAudioOutputRoute.speaker
          : TelephoneAudioOutputRoute.autoDevice,
    );
  }

  Future<void> setAudioOutputRoute(TelephoneAudioOutputRoute route) async {
    _preferredAudioOutputRoute = route;

    final room = _room;
    if (room == null || !_status.isConnected) {
      _emit(
        _status.copyWith(
          speakerEnabled: route == TelephoneAudioOutputRoute.speaker,
          audioOutputRoute: route,
          message: _status.message,
        ),
      );
      return;
    }

    await _applyAudioOutputRoute(room, route);
    _emit(_snapshotStatus(room, state: _status.state));
  }

  Future<void> disconnect() async {
    final room = _room;
    final listener = _listener;
    _room = null;
    _listener = null;

    if (listener != null) {
      await listener.dispose();
    }

    if (room != null) {
      try {
        await room.disconnect();
      } catch (_) {
        // no-op: we still want to release local resources.
      }
      await room.dispose();
    }

    _emit(const TelephoneLiveKitStatus.idle());
  }

  Future<void> _connect(TelephoneSessionDetail session) async {
    if (_status.roomId != session.roomId) {
      // A new call starts unmuted.
      _wantMicrophone = true;
    }
    try {
      await _ensureMicrophonePermission();
      await CallAudio.enableCallMode();

      _emit(
        TelephoneLiveKitStatus(
          state: TelephoneLiveKitConnectionState.connecting,
          roomId: session.roomId,
          roomName: session.liveKit.roomName,
          participantIdentity: session.liveKit.participantIdentity,
          remoteParticipantCount: 0,
          remoteAudioTrackCount: 0,
          microphoneEnabled: false,
          speakerEnabled:
              _preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker,
          audioOutputRoute: _preferredAudioOutputRoute,
          message: tr(
            'Getting LiveKit access...',
            'Mengambil akses LiveKit...',
          ),
        ),
      );

      final access = await TelephoneSessionService.getLiveKitAccess(
        session.roomId,
        fallbackInfo: session.liveKit,
      );
      final serverUrl = ApiConfig.resolveExternalUrl(access.serverUrl);
      if (serverUrl.isEmpty) {
        throw AuthServiceException(
          tr('Invalid LiveKit server.', 'Server LiveKit tidak valid.'),
        );
      }

      await disconnect();

      final room = Room();
      final listener = room.createListener();
      _room = room;
      _listener = listener;
      _bindRoomEvents(room, listener);

      _emit(
        _status.copyWith(
          state: TelephoneLiveKitConnectionState.connecting,
          roomId: session.roomId,
          roomName: access.roomName,
          participantIdentity: access.participantIdentity,
          message: tr(
            'Connecting to the audio room...',
            'Menghubungkan ke ruang audio...',
          ),
        ),
      );

      await room.prepareConnection(serverUrl, access.token);
      await room.connect(serverUrl, access.token);
      await room.localParticipant?.setMicrophoneEnabled(_wantMicrophone);
      await _applyAudioOutputRoute(room, _preferredAudioOutputRoute);
      if (!room.canPlaybackAudio) {
        await room.startAudio();
      }

      _emit(
        _snapshotStatus(
          room,
          state: TelephoneLiveKitConnectionState.connected,
          roomId: session.roomId,
          roomName: access.roomName,
          participantIdentity: access.participantIdentity,
          microphoneEnabled: _wantMicrophone,
        ),
      );
    } catch (error) {
      await disconnect();
      _emit(
        TelephoneLiveKitStatus(
          state: TelephoneLiveKitConnectionState.failed,
          roomId: session.roomId,
          roomName: session.liveKit.roomName,
          participantIdentity: session.liveKit.participantIdentity,
          remoteParticipantCount: 0,
          remoteAudioTrackCount: 0,
          microphoneEnabled: false,
          speakerEnabled:
              _preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker,
          audioOutputRoute: _preferredAudioOutputRoute,
          message: error.toString(),
        ),
      );
      rethrow;
    }
  }

  Future<void> _ensureMicrophonePermission() =>
      ensureCallPermissions(camera: false);

  void _bindRoomEvents(Room room, EventsListener<RoomEvent> listener) {
    listener
      ..on<RoomConnectedEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
          ),
        );
      })
      ..on<ParticipantConnectedEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
          ),
        );
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
          ),
        );
      })
      ..on<TrackSubscribedEvent>((event) {
        final isAudioTrack = event.track is RemoteAudioTrack;
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
            fallbackMessage: isAudioTrack
                ? tr(
                    'Remote audio track subscribed. Output ${_preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker ? 'Speaker' : 'Auto device'} is on.',
                    'Trek audio lawan bicara diterima. Keluaran ${_preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker ? 'Pengeras suara' : 'Perangkat otomatis'} aktif.',
                  )
                : null,
          ),
        );
      })
      ..on<TrackUnsubscribedEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
          ),
        );
      })
      ..on<TrackSubscriptionExceptionEvent>((event) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
            fallbackMessage: tr(
              'Remote audio track failed to subscribe: ${event.reason.name}.',
              'Trek audio lawan bicara gagal diterima: ${event.reason.name}.',
            ),
          ),
        );
      })
      ..on<RoomReconnectingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.reconnecting,
            fallbackMessage: tr(
              'Audio connection lost, trying to reconnect...',
              'Koneksi audio terputus, mencoba menyambung ulang...',
            ),
          ),
        );
      })
      ..on<RoomResumingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.reconnecting,
            fallbackMessage: tr(
              'Resuming the audio session...',
              'Melanjutkan sesi audio...',
            ),
          ),
        );
      })
      ..on<RoomReconnectedEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.connected,
          ),
        );
      })
      ..on<RoomDisconnectedEvent>((event) {
        _emit(
          _status.copyWith(
            state: TelephoneLiveKitConnectionState.disconnected,
            remoteParticipantCount: 0,
            remoteAudioTrackCount: 0,
            microphoneEnabled: false,
            speakerEnabled:
                _preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker,
            audioOutputRoute: _preferredAudioOutputRoute,
            message:
                event.reason?.name ??
                tr('Audio room disconnected.', 'Ruang audio terputus.'),
          ),
        );
      });
  }

  Future<void> _applyAudioOutputRoute(
    Room room,
    TelephoneAudioOutputRoute route,
  ) async {
    if (kIsWeb) {
      return;
    }

    try {
      await CallAudio.select(_output);
    } catch (_) {
      // Fall back to the plain speaker switch if the device is not available.
      await room.setSpeakerOn(
        route == TelephoneAudioOutputRoute.speaker,
        forceSpeakerOutput: route == TelephoneAudioOutputRoute.speaker,
      );
    }
  }

  TelephoneLiveKitStatus _snapshotStatus(
    Room room, {
    required TelephoneLiveKitConnectionState state,
    String? roomId,
    String? roomName,
    String? participantIdentity,
    bool? microphoneEnabled,
    String? fallbackMessage,
  }) {
    final remoteParticipantCount = room.remoteParticipants.length;
    final remoteAudioTrackCount = _countSubscribedRemoteAudioTracks(room);
    final effectiveMicrophoneEnabled =
        microphoneEnabled ?? _status.microphoneEnabled;
    return _status.copyWith(
      state: state,
      roomId: roomId ?? _status.roomId,
      roomName: roomName ?? _status.roomName,
      participantIdentity: participantIdentity ?? _status.participantIdentity,
      remoteParticipantCount: remoteParticipantCount,
      remoteAudioTrackCount: remoteAudioTrackCount,
      microphoneEnabled: effectiveMicrophoneEnabled,
      speakerEnabled:
          _preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker,
      audioOutputRoute: _preferredAudioOutputRoute,
      message: _buildDiagnosticMessage(
        remoteParticipantCount: remoteParticipantCount,
        remoteAudioTrackCount: remoteAudioTrackCount,
        fallbackMessage: fallbackMessage,
      ),
    );
  }

  int _countSubscribedRemoteAudioTracks(Room room) {
    var total = 0;
    for (final participant in room.remoteParticipants.values) {
      total += participant.audioTrackPublications
          .where((publication) => publication.subscribed)
          .length;
    }
    return total;
  }

  String _buildDiagnosticMessage({
    required int remoteParticipantCount,
    required int remoteAudioTrackCount,
    String? fallbackMessage,
  }) {
    final routeLabel =
        _preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker
        ? tr('Speaker', 'Pengeras suara')
        : tr('Auto device', 'Perangkat otomatis');

    if (fallbackMessage != null && fallbackMessage.trim().isNotEmpty) {
      return tr(
        '$fallbackMessage Remote participants: $remoteParticipantCount • Remote audio tracks: $remoteAudioTrackCount • Output: $routeLabel.',
        '$fallbackMessage Peserta lain: $remoteParticipantCount • Trek audio lawan bicara: $remoteAudioTrackCount • Keluaran: $routeLabel.',
      );
    }

    if (remoteParticipantCount <= 0) {
      return tr(
        'The LiveKit room is connected, but the other person has not joined yet. Output: $routeLabel.',
        'Ruang LiveKit tersambung, tetapi lawan bicara belum bergabung. Keluaran: $routeLabel.',
      );
    }

    if (remoteAudioTrackCount <= 0) {
      return tr(
        'The other person has joined, but their audio track is not subscribed yet. Check their microphone and permissions. Output: $routeLabel.',
        'Lawan bicara sudah bergabung, tetapi trek audio lawan bicara belum diterima. Cek mikrofon lawan bicara dan izin mikrofon. Keluaran: $routeLabel.',
      );
    }

    return tr(
      'Remote audio is in. Active output: $routeLabel. TWS or earbuds stay in use in auto device mode.',
      'Audio lawan bicara sudah masuk. Keluaran aktif: $routeLabel. TWS atau eartip akan tetap dipakai saat mode perangkat otomatis.',
    );
  }

  void _emit(TelephoneLiveKitStatus nextStatus) {
    _status = nextStatus;
    if (!_statusController.isClosed) {
      _statusController.add(nextStatus);
    }
  }
}
