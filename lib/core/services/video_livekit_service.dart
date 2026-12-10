import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'media_permissions.dart';
import 'call_audio.dart';
import 'video_session_service.dart';
import '../l10n/app_language.dart';

enum VideoLiveKitConnectionState {
  idle,
  connecting,
  connected,
  reconnecting,
  disconnected,
  unsupported,
  failed,
}

enum VideoAudioOutputRoute { autoDevice, speaker }

class VideoLiveKitStatus {
  const VideoLiveKitStatus({
    required this.state,
    required this.roomId,
    required this.roomName,
    required this.participantIdentity,
    required this.remoteParticipantCount,
    required this.remoteVideoTrackCount,
    required this.remoteAudioTrackCount,
    required this.microphoneEnabled,
    required this.cameraEnabled,
    required this.speakerEnabled,
    required this.audioOutputRoute,
    required this.cameraPosition,
    required this.message,
  });

  const VideoLiveKitStatus.idle()
    : state = VideoLiveKitConnectionState.idle,
      roomId = '',
      roomName = '',
      participantIdentity = '',
      remoteParticipantCount = 0,
      remoteVideoTrackCount = 0,
      remoteAudioTrackCount = 0,
      microphoneEnabled = false,
      cameraEnabled = false,
      speakerEnabled = false,
      audioOutputRoute = VideoAudioOutputRoute.autoDevice,
      cameraPosition = CameraPosition.front,
      message = '';

  final VideoLiveKitConnectionState state;
  final String roomId;
  final String roomName;
  final String participantIdentity;
  final int remoteParticipantCount;
  final int remoteVideoTrackCount;
  final int remoteAudioTrackCount;
  final bool microphoneEnabled;
  final bool cameraEnabled;
  final bool speakerEnabled;
  final VideoAudioOutputRoute audioOutputRoute;
  final CameraPosition cameraPosition;
  final String message;

  bool get isConnected => state == VideoLiveKitConnectionState.connected;
  bool get isConnecting => state == VideoLiveKitConnectionState.connecting;

  String get label {
    switch (state) {
      case VideoLiveKitConnectionState.idle:
        return tr('Not connected', 'Belum terhubung');
      case VideoLiveKitConnectionState.connecting:
        return tr('Connecting video', 'Menghubungkan video');
      case VideoLiveKitConnectionState.connected:
        if (remoteParticipantCount <= 0) {
          return tr(
            'Waiting for the other person to join',
            'Menunggu lawan bicara bergabung',
          );
        }
        return remoteVideoTrackCount > 0
            ? tr('Video connected', 'Video terhubung')
            : tr('Video not showing yet', 'Video belum tampil');
      case VideoLiveKitConnectionState.reconnecting:
        return tr('Reconnecting video', 'Menyambung ulang video');
      case VideoLiveKitConnectionState.disconnected:
        return tr('Video disconnected', 'Video terputus');
      case VideoLiveKitConnectionState.unsupported:
        return tr('LiveKit is off', 'LiveKit nonaktif');
      case VideoLiveKitConnectionState.failed:
        return tr('Video failed to connect', 'Video gagal terhubung');
    }
  }

  VideoLiveKitStatus copyWith({
    VideoLiveKitConnectionState? state,
    String? roomId,
    String? roomName,
    String? participantIdentity,
    int? remoteParticipantCount,
    int? remoteVideoTrackCount,
    int? remoteAudioTrackCount,
    bool? microphoneEnabled,
    bool? cameraEnabled,
    bool? speakerEnabled,
    VideoAudioOutputRoute? audioOutputRoute,
    CameraPosition? cameraPosition,
    String? message,
  }) {
    return VideoLiveKitStatus(
      state: state ?? this.state,
      roomId: roomId ?? this.roomId,
      roomName: roomName ?? this.roomName,
      participantIdentity: participantIdentity ?? this.participantIdentity,
      remoteParticipantCount:
          remoteParticipantCount ?? this.remoteParticipantCount,
      remoteVideoTrackCount:
          remoteVideoTrackCount ?? this.remoteVideoTrackCount,
      remoteAudioTrackCount:
          remoteAudioTrackCount ?? this.remoteAudioTrackCount,
      microphoneEnabled: microphoneEnabled ?? this.microphoneEnabled,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      speakerEnabled: speakerEnabled ?? this.speakerEnabled,
      audioOutputRoute: audioOutputRoute ?? this.audioOutputRoute,
      cameraPosition: cameraPosition ?? this.cameraPosition,
      message: message ?? this.message,
    );
  }
}

class VideoLiveKitService {
  VideoLiveKitService._();

  static final VideoLiveKitService instance = VideoLiveKitService._();

  final StreamController<VideoLiveKitStatus> _statusController =
      StreamController<VideoLiveKitStatus>.broadcast();

  VideoLiveKitStatus _status = const VideoLiveKitStatus.idle();
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  Future<void>? _connectingTask;

  /// What the user chose, kept even before the room connects.
  bool _wantMicrophone = true;

  /// Video calls are held away from the face, so the speaker is the default.
  CallAudioOutput _output = CallAudioOutput.speaker;

  VideoAudioOutputRoute get _preferredAudioOutputRoute =>
      _output == CallAudioOutput.speaker
      ? VideoAudioOutputRoute.speaker
      : VideoAudioOutputRoute.autoDevice;

  bool get wantsMicrophone => _wantMicrophone;
  CallAudioOutput get audioOutput => _output;

  Stream<VideoLiveKitStatus> get statusStream => _statusController.stream;
  VideoLiveKitStatus get status => _status;

  VideoTrack? get localVideoTrack {
    final publication =
        _room?.localParticipant?.videoTrackPublications.firstOrNull;
    return publication?.track;
  }

  VideoTrack? get remoteVideoTrack {
    for (final participant
        in _room?.remoteParticipants.values ?? const <RemoteParticipant>[]) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null && !track.muted) {
          return track;
        }
      }
    }
    return null;
  }

  Future<void> ensureConnected(VideoSessionDetail session) {
    if (!ApiConfig.enableLiveKit || !session.liveKit.enabled) {
      _emit(
        const VideoLiveKitStatus.idle().copyWith(
          state: VideoLiveKitConnectionState.unsupported,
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

  /// Mutes or unmutes. Works before the room connects too: the choice is
  /// applied as soon as it does.
  Future<void> toggleMicrophone() async {
    _wantMicrophone = !_wantMicrophone;
    final room = _room;
    if (room != null && _status.isConnected) {
      await room.localParticipant?.setMicrophoneEnabled(_wantMicrophone);
    }
    _emit(_status.copyWith(microphoneEnabled: _wantMicrophone, message: ''));
  }

  Future<void> toggleSpeaker() => setOutput(
    _output == CallAudioOutput.speaker
        ? CallAudioOutput.earpiece
        : CallAudioOutput.speaker,
  );

  /// Sends the call audio to the speaker, earpiece or a headset.
  Future<void> setOutput(CallAudioOutput output) async {
    _output = output;
    final room = _room;
    if (room != null && _status.isConnected) {
      await _applyAudioOutputRoute(room, _preferredAudioOutputRoute);
    }
    _emit(
      _status.copyWith(
        speakerEnabled: output == CallAudioOutput.speaker,
        audioOutputRoute: _preferredAudioOutputRoute,
        message: '',
      ),
    );
  }

  Future<void> toggleCamera() async {
    final room = _room;
    if (room == null || !_status.isConnected) {
      return;
    }

    final nextValue = !_status.cameraEnabled;
    await room.localParticipant?.setCameraEnabled(nextValue);
    _emit(
      _snapshotStatus(room, state: _status.state, cameraEnabled: nextValue),
    );
  }

  /// Android takes the camera away from an app that is not visible. When
  /// the call screen is back, start the camera again so the other side sees
  /// a moving picture instead of a frozen one.
  Future<void> recoverCameraAfterBackground() async {
    final room = _room;
    final track = localVideoTrack;
    if (room == null ||
        !_status.isConnected ||
        !_status.cameraEnabled ||
        track is! LocalVideoTrack) {
      return;
    }
    try {
      await track.restartTrack();
    } catch (_) {
      // A fresh camera track is the fallback.
      try {
        await room.localParticipant?.setCameraEnabled(false);
        await room.localParticipant?.setCameraEnabled(true);
      } catch (_) {}
    }
    _emit(_snapshotStatus(room, state: _status.state, cameraEnabled: true));
  }

  Future<void> flipCamera() async {
    final track = localVideoTrack;
    if (track is! LocalVideoTrack || !_status.isConnected) {
      return;
    }

    final nextPosition = _status.cameraPosition.switched();
    await track.setCameraPosition(nextPosition);
    _emit(
      _status.copyWith(
        cameraPosition: nextPosition,
        message: tr(
          'Camera switched to the ${nextPosition == CameraPosition.front ? 'front' : 'back'}.',
          'Kamera berpindah ke ${nextPosition == CameraPosition.front ? 'depan' : 'belakang'}.',
        ),
      ),
    );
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
        // no-op
      }
      await room.dispose();
    }

    _emit(const VideoLiveKitStatus.idle());
  }

  Future<void> _connect(VideoSessionDetail session) async {
    try {
      await _ensureMediaPermissions();
      if (_status.roomId != session.roomId) {
        _wantMicrophone = true;
      }
      await CallAudio.enableCallMode();

      _emit(
        VideoLiveKitStatus(
          state: VideoLiveKitConnectionState.connecting,
          roomId: session.roomId,
          roomName: session.liveKit.roomName,
          participantIdentity: session.liveKit.participantIdentity,
          remoteParticipantCount: 0,
          remoteVideoTrackCount: 0,
          remoteAudioTrackCount: 0,
          microphoneEnabled: false,
          cameraEnabled: false,
          speakerEnabled:
              _preferredAudioOutputRoute == VideoAudioOutputRoute.speaker,
          audioOutputRoute: _preferredAudioOutputRoute,
          cameraPosition: _status.cameraPosition,
          message: tr(
            'Getting LiveKit access...',
            'Mengambil akses LiveKit...',
          ),
        ),
      );

      final access = await VideoSessionService.getLiveKitAccess(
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
          state: VideoLiveKitConnectionState.connecting,
          roomId: session.roomId,
          roomName: access.roomName,
          participantIdentity: access.participantIdentity,
          message: tr(
            'Connecting to the video room...',
            'Menghubungkan ke ruang video...',
          ),
        ),
      );

      await room.prepareConnection(serverUrl, access.token);
      await room.connect(serverUrl, access.token);
      await room.localParticipant?.setCameraEnabled(true);
      await room.localParticipant?.setMicrophoneEnabled(_wantMicrophone);
      await _applyAudioOutputRoute(room, _preferredAudioOutputRoute);
      if (!room.canPlaybackAudio) {
        await room.startAudio();
      }

      _emit(
        _snapshotStatus(
          room,
          state: VideoLiveKitConnectionState.connected,
          roomId: session.roomId,
          roomName: access.roomName,
          participantIdentity: access.participantIdentity,
          microphoneEnabled: _wantMicrophone,
          cameraEnabled: true,
        ),
      );
    } catch (error) {
      await disconnect();
      _emit(
        VideoLiveKitStatus(
          state: VideoLiveKitConnectionState.failed,
          roomId: session.roomId,
          roomName: session.liveKit.roomName,
          participantIdentity: session.liveKit.participantIdentity,
          remoteParticipantCount: 0,
          remoteVideoTrackCount: 0,
          remoteAudioTrackCount: 0,
          microphoneEnabled: false,
          cameraEnabled: false,
          speakerEnabled:
              _preferredAudioOutputRoute == VideoAudioOutputRoute.speaker,
          audioOutputRoute: _preferredAudioOutputRoute,
          cameraPosition: _status.cameraPosition,
          message: error.toString(),
        ),
      );
      rethrow;
    }
  }

  Future<void> _ensureMediaPermissions() => ensureCallPermissions(camera: true);

  void _bindRoomEvents(Room room, EventsListener<RoomEvent> listener) {
    listener
      ..on<RoomConnectedEvent>((_) {
        _emit(
          _snapshotStatus(room, state: VideoLiveKitConnectionState.connected),
        );
      })
      ..on<ParticipantConnectedEvent>((_) {
        _emit(
          _snapshotStatus(room, state: VideoLiveKitConnectionState.connected),
        );
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        _emit(
          _snapshotStatus(room, state: VideoLiveKitConnectionState.connected),
        );
      })
      ..on<TrackSubscribedEvent>((event) {
        final isVideoTrack = event.track is RemoteVideoTrack;
        final isAudioTrack = event.track is RemoteAudioTrack;
        _emit(
          _snapshotStatus(
            room,
            state: VideoLiveKitConnectionState.connected,
            fallbackMessage: isVideoTrack
                ? tr(
                    'Remote video subscribed.',
                    'Video lawan bicara sudah diterima.',
                  )
                : (isAudioTrack
                      ? tr(
                          'Remote audio subscribed.',
                          'Audio lawan bicara sudah diterima.',
                        )
                      : null),
          ),
        );
      })
      ..on<TrackUnsubscribedEvent>((_) {
        _emit(
          _snapshotStatus(room, state: VideoLiveKitConnectionState.connected),
        );
      })
      ..on<TrackSubscriptionExceptionEvent>((event) {
        _emit(
          _snapshotStatus(
            room,
            state: VideoLiveKitConnectionState.connected,
            fallbackMessage: tr(
              'Remote track failed to subscribe: ${event.reason.name}.',
              'Trek lawan bicara gagal diterima: ${event.reason.name}.',
            ),
          ),
        );
      })
      ..on<RoomReconnectingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: VideoLiveKitConnectionState.reconnecting,
            fallbackMessage: tr(
              'Video connection lost, trying to reconnect...',
              'Koneksi video terputus, mencoba menyambung ulang...',
            ),
          ),
        );
      })
      ..on<RoomResumingEvent>((_) {
        _emit(
          _snapshotStatus(
            room,
            state: VideoLiveKitConnectionState.reconnecting,
            fallbackMessage: tr(
              'Resuming the video session...',
              'Melanjutkan sesi video...',
            ),
          ),
        );
      })
      ..on<RoomReconnectedEvent>((_) {
        _emit(
          _snapshotStatus(room, state: VideoLiveKitConnectionState.connected),
        );
      })
      ..on<RoomDisconnectedEvent>((event) {
        _emit(
          _status.copyWith(
            state: VideoLiveKitConnectionState.disconnected,
            remoteParticipantCount: 0,
            remoteVideoTrackCount: 0,
            remoteAudioTrackCount: 0,
            microphoneEnabled: false,
            cameraEnabled: false,
            speakerEnabled:
                _preferredAudioOutputRoute == VideoAudioOutputRoute.speaker,
            audioOutputRoute: _preferredAudioOutputRoute,
            message:
                event.reason?.name ??
                tr('Video room disconnected.', 'Ruang video terputus.'),
          ),
        );
      });
  }

  Future<void> _applyAudioOutputRoute(
    Room room,
    VideoAudioOutputRoute route,
  ) async {
    if (kIsWeb) {
      return;
    }

    try {
      await CallAudio.select(_output);
      return;
    } catch (_) {
      // Fall back to LiveKit's own speaker switch below.
    }

    switch (route) {
      case VideoAudioOutputRoute.autoDevice:
        await room.setSpeakerOn(false, forceSpeakerOutput: false);
        break;
      case VideoAudioOutputRoute.speaker:
        await room.setSpeakerOn(true, forceSpeakerOutput: true);
        break;
    }
  }

  VideoLiveKitStatus _snapshotStatus(
    Room room, {
    required VideoLiveKitConnectionState state,
    String? roomId,
    String? roomName,
    String? participantIdentity,
    bool? microphoneEnabled,
    bool? cameraEnabled,
    String? fallbackMessage,
  }) {
    final remoteParticipantCount = room.remoteParticipants.length;
    final remoteVideoTrackCount = _countSubscribedRemoteVideoTracks(room);
    final remoteAudioTrackCount = _countSubscribedRemoteAudioTracks(room);
    return _status.copyWith(
      state: state,
      roomId: roomId ?? _status.roomId,
      roomName: roomName ?? _status.roomName,
      participantIdentity: participantIdentity ?? _status.participantIdentity,
      remoteParticipantCount: remoteParticipantCount,
      remoteVideoTrackCount: remoteVideoTrackCount,
      remoteAudioTrackCount: remoteAudioTrackCount,
      microphoneEnabled: microphoneEnabled ?? _status.microphoneEnabled,
      cameraEnabled: cameraEnabled ?? _status.cameraEnabled,
      speakerEnabled:
          _preferredAudioOutputRoute == VideoAudioOutputRoute.speaker,
      audioOutputRoute: _preferredAudioOutputRoute,
      message: _buildDiagnosticMessage(
        remoteParticipantCount: remoteParticipantCount,
        remoteVideoTrackCount: remoteVideoTrackCount,
        remoteAudioTrackCount: remoteAudioTrackCount,
        fallbackMessage: fallbackMessage,
      ),
    );
  }

  int _countSubscribedRemoteVideoTracks(Room room) {
    var total = 0;
    for (final participant in room.remoteParticipants.values) {
      total += participant.videoTrackPublications
          .where((publication) => publication.subscribed)
          .length;
    }
    return total;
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
    required int remoteVideoTrackCount,
    required int remoteAudioTrackCount,
    String? fallbackMessage,
  }) {
    if (fallbackMessage != null && fallbackMessage.trim().isNotEmpty) {
      return '$fallbackMessage Remote participant: $remoteParticipantCount • Remote video: $remoteVideoTrackCount • Remote audio: $remoteAudioTrackCount.';
    }

    if (remoteParticipantCount <= 0) {
      return tr(
        'The LiveKit room is connected, but the other person has not joined yet.',
        'Ruang LiveKit tersambung, tetapi lawan bicara belum bergabung.',
      );
    }

    if (remoteVideoTrackCount <= 0) {
      return tr(
        'The other person has joined, but their video is not showing yet.',
        'Lawan bicara sudah bergabung, tetapi video lawan bicara belum tampil.',
      );
    }

    return tr(
      'Remote video and audio are ready.',
      'Video dan audio lawan bicara siap ditampilkan.',
    );
  }

  void _emit(VideoLiveKitStatus nextStatus) {
    _status = nextStatus;
    if (!_statusController.isClosed) {
      _statusController.add(nextStatus);
    }
  }
}
