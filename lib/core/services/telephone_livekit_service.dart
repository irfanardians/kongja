import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'call_audio.dart';
import 'telephone_session_service.dart';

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
        return 'Belum terhubung';
      case TelephoneLiveKitConnectionState.connecting:
        return 'Menghubungkan audio';
      case TelephoneLiveKitConnectionState.connected:
        if (remoteParticipantCount <= 0) {
          return 'Menunggu lawan bicara join';
        }
        return remoteAudioTrackCount > 0
            ? 'Audio terhubung'
            : 'Room terhubung, audio belum masuk';
      case TelephoneLiveKitConnectionState.reconnecting:
        return 'Menyambung ulang audio';
      case TelephoneLiveKitConnectionState.disconnected:
        return 'Audio terputus';
      case TelephoneLiveKitConnectionState.unsupported:
        return 'LiveKit nonaktif';
      case TelephoneLiveKitConnectionState.failed:
        return 'Audio gagal terhubung';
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
        return 'Auto device';
      case TelephoneAudioOutputRoute.speaker:
        return 'Speaker';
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
          message: 'Backend belum mengaktifkan LiveKit untuk sesi ini.',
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
          message: 'Mengambil akses LiveKit...',
        ),
      );

      final access = await TelephoneSessionService.getLiveKitAccess(
        session.roomId,
        fallbackInfo: session.liveKit,
      );
      final serverUrl = ApiConfig.resolveExternalUrl(access.serverUrl);
      if (serverUrl.isEmpty) {
        throw const AuthServiceException('Server LiveKit tidak valid.');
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
          message: 'Menghubungkan ke room audio...',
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

  Future<void> _ensureMicrophonePermission() async {
    if (kIsWeb) {
      return;
    }

    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      throw const AuthServiceException(
        'Izin mikrofon diperlukan untuk telephone session.',
      );
    }
  }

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
                ? 'Track audio remote tersubscribe. Output ${_preferredAudioOutputRoute == TelephoneAudioOutputRoute.speaker ? 'Speaker' : 'Auto device'} aktif.'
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
            fallbackMessage:
                'Track audio remote gagal tersubscribe: ${event.reason.name}.',
          ),
        );
      })
      ..on<RoomReconnectingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.reconnecting,
            fallbackMessage:
                'Koneksi audio terputus, mencoba menyambung ulang...',
          ),
        );
      })
      ..on<RoomResumingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: TelephoneLiveKitConnectionState.reconnecting,
            fallbackMessage: 'Melanjutkan sesi audio...',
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
            message: event.reason?.name ?? 'Room audio terputus.',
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
        ? 'Speaker'
        : 'Auto device';

    if (fallbackMessage != null && fallbackMessage.trim().isNotEmpty) {
      return '$fallbackMessage Remote participant: $remoteParticipantCount • Remote audio track: $remoteAudioTrackCount • Output: $routeLabel.';
    }

    if (remoteParticipantCount <= 0) {
      return 'Room LiveKit tersambung, tetapi lawan bicara belum join. Output: $routeLabel.';
    }

    if (remoteAudioTrackCount <= 0) {
      return 'Lawan bicara sudah join, tetapi track audio remote belum tersubscribe. Cek publish mic lawan bicara dan izin mikrofon. Output: $routeLabel.';
    }

    return 'Audio remote sudah masuk. Output aktif: $routeLabel. TWS atau eartip akan tetap dipakai saat mode auto device.';
  }

  void _emit(TelephoneLiveKitStatus nextStatus) {
    _status = nextStatus;
    if (!_statusController.isClosed) {
      _statusController.add(nextStatus);
    }
  }
}
