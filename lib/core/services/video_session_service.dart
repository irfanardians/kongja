import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/auth_session.dart';
import '../config/api_config.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'chat_service.dart';
import 'telephone_session_service.dart';
import '../l10n/app_language.dart';

typedef VideoSessionDetail = TelephoneSessionDetail;
typedef VideoLiveKitInfo = TelephoneLiveKitInfo;
typedef VideoLiveKitAccess = TelephoneLiveKitAccess;

class VideoSessionService {
  VideoSessionService._();

  static final VideoCallRealtimeClient realtime =
      VideoCallRealtimeClient.instance;

  static Future<VideoSessionDetail> createSession({
    required String talentAccountId,
  }) async {
    final session = await ChatService.createCallSession(
      talentAccountId: talentAccountId,
      channelType: 'video',
    );
    if (session.roomId.trim().isEmpty) {
      throw AuthServiceException(
        tr(
          'The video session was created, but its room ID was not found.',
          'Sesi video berhasil dibuat tetapi ruang ID tidak ditemukan.',
        ),
      );
    }

    return getSessionDetail(session.roomId, forceRefresh: true);
  }

  static Future<VideoSessionDetail> getSessionDetail(
    String roomId, {
    bool forceRefresh = false,
  }) {
    return TelephoneSessionService.getSessionDetail(
      roomId,
      forceRefresh: forceRefresh,
    );
  }

  static Future<List<TelephoneSessionListItem>> getVideoSessions({
    bool forceRefresh = false,
  }) async {
    final decoded = await ApiClient.getJson(
      '/video-sessions',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: const Duration(seconds: 30),
    );

    final candidates = <dynamic>[];
    if (decoded is Map<String, dynamic>) {
      candidates.addAll([
        decoded['data'],
        decoded['items'],
        decoded['results'],
      ]);
    } else {
      candidates.add(decoded);
    }

    for (final candidate in candidates) {
      if (candidate is List) {
        return candidate
            .map(TelephoneSessionService.parseVideoSessionListItem)
            .whereType<TelephoneSessionListItem>()
            .toList(growable: false);
      }
    }

    final singleItem = TelephoneSessionService.parseVideoSessionListItem(
      decoded,
    );
    if (singleItem != null) {
      return [singleItem];
    }

    return const [];
  }

  static Future<VideoLiveKitAccess> getLiveKitAccess(
    String roomId, {
    bool forceRefresh = true,
    VideoLiveKitInfo? fallbackInfo,
  }) {
    return TelephoneSessionService.getLiveKitAccess(
      roomId,
      forceRefresh: forceRefresh,
      fallbackInfo: fallbackInfo,
    );
  }

  static Future<VideoSessionDetail> ring(String roomId) {
    return _postAction(roomId, '/video-call/$roomId/ring');
  }

  static Future<VideoSessionDetail> accept(String roomId) {
    return _postAction(roomId, '/video-call/$roomId/accept');
  }

  static Future<VideoSessionDetail> reject(String roomId) {
    return _postAction(roomId, '/video-call/$roomId/reject');
  }

  static Future<VideoSessionDetail> endCall(String roomId) {
    return _postAction(roomId, '/video-call/$roomId/end');
  }

  static Future<VideoSessionDetail> endTransaction(String roomId) {
    return _postAction(roomId, '/video-call/$roomId/end-transaction');
  }

  static Future<VideoSessionDetail> extend(
    String roomId, {
    required int expectedCoinAmount,
  }) {
    return TelephoneSessionService.extend(
      roomId,
      expectedCoinAmount: expectedCoinAmount,
    );
  }

  static Future<VideoSessionDetail> report(
    String roomId, {
    required String reason,
    String details = '',
  }) {
    return TelephoneSessionService.report(
      roomId,
      reason: reason,
      details: details,
    );
  }

  static void invalidateCache([String? roomId]) {
    ApiClient.invalidateCache('/video-sessions');
    TelephoneSessionService.invalidateCache(roomId);
  }

  static Future<VideoSessionDetail> _postAction(
    String roomId,
    String path,
  ) async {
    final trimmedRoomId = roomId.trim();
    final response = await ApiClient.postJson(path, authorized: true);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        TelephoneSessionService.extractMessage(
          response.body,
          fallback: tr(
            'Video session action failed.',
            'Aksi sesi video gagal.',
          ),
        ),
      );
    }

    invalidateCache(trimmedRoomId);
    return getSessionDetail(trimmedRoomId, forceRefresh: true);
  }
}

class VideoCallEvent {
  const VideoCallEvent({
    required this.event,
    required this.roomId,
    required this.payload,
  });

  final String event;
  final String roomId;
  final Map<String, dynamic> payload;
}

class VideoCallRealtimeClient {
  VideoCallRealtimeClient._();

  static final VideoCallRealtimeClient instance = VideoCallRealtimeClient._();

  final StreamController<VideoCallEvent> _eventController =
      StreamController<VideoCallEvent>.broadcast();
  io.Socket? _socket;
  String _token = '';
  final Set<String> _joinedRooms = <String>{};

  Stream<VideoCallEvent> get eventStream => _eventController.stream;

  Future<void> connect() async {
    final token = AuthSession.instance.accessToken ?? '';
    final socketUrl = '${ApiConfig.socketBaseUrl}/video-call';

    if (_socket != null && _token != token) {
      _socket?.dispose();
      _socket = null;
      _token = '';
      _joinedRooms.clear();
    }

    if (_socket != null) {
      await _waitForConnection(_socket!);
      return;
    }

    final socket = io.io(
      socketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableReconnection()
          .disableAutoConnect()
          .setExtraHeaders(
            token.isNotEmpty ? {'Authorization': 'Bearer $token'} : {},
          )
          .setAuth(token.isNotEmpty ? {'token': token} : {})
          .build(),
    );

    _socket = socket;
    _token = token;
    _bindEvents(socket);
    await _waitForConnection(socket);
  }

  Future<void> ensureRoomSubscription(String roomId) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      return;
    }

    await connect();
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw AuthServiceException(
        tr(
          'The realtime video connection is not ready.',
          'Koneksi waktu nyata video belum siap.',
        ),
      );
    }

    if (_joinedRooms.add(trimmedRoomId)) {
      socket.emitWithAck('join_room', {'room_id': trimmedRoomId}, ack: (_) {});
    }
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    _token = '';
    _joinedRooms.clear();
  }

  Future<void> _waitForConnection(io.Socket socket) async {
    if (socket.connected) {
      return;
    }

    final completer = Completer<void>();
    late void Function(dynamic) onConnect;
    late void Function(dynamic) onError;

    onConnect = (_) {
      socket.off('connect', onConnect);
      socket.off('connect_error', onError);
      socket.off('error', onError);
      if (!completer.isCompleted) {
        completer.complete();
      }
    };

    onError = (dynamic error) {
      socket.off('connect', onConnect);
      socket.off('connect_error', onError);
      socket.off('error', onError);
      if (!completer.isCompleted) {
        completer.completeError(
          AuthServiceException(
            tr(
              'Realtime video connection failed: $error',
              'Koneksi waktu nyata video gagal: $error',
            ),
          ),
        );
      }
    };

    socket.on('connect', onConnect);
    socket.on('connect_error', onError);
    socket.on('error', onError);
    socket.connect();
    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        socket.off('connect', onConnect);
        socket.off('connect_error', onError);
        socket.off('error', onError);
        throw AuthServiceException(
          tr(
            'The realtime video connection timed out.',
            'Waktu habis koneksi waktu nyata video.',
          ),
        );
      },
    );
  }

  void _bindEvents(io.Socket socket) {
    socket.on('video_call_ringing', (payload) {
      _emit('video_call_ringing', payload);
    });
    socket.on('video_call_accepted', (payload) {
      _emit('video_call_accepted', payload);
    });
    socket.on('video_call_rejected', (payload) {
      _emit('video_call_rejected', payload);
    });
    socket.on('video_call_ended', (payload) {
      _emit('video_call_ended', payload);
    });
    socket.on('video_call_auto_ended', (payload) {
      _emit('video_call_auto_ended', payload);
    });
    socket.on('video_call_transaction_completed', (payload) {
      _emit('video_call_transaction_completed', payload);
    });
    for (final event in const [
      'video_call_missed',
      'video_call_extended',
      'video_call_extension_requested',
      'video_call_extension_rejected',
      'video_call_extension_failed',
      'video_call_reported',
    ]) {
      socket.on(event, (payload) {
        _emit(event, payload);
      });
    }
    socket.on('connect_error', (payload) {
      _emit('connect_error', payload);
    });
  }

  void _emit(String event, dynamic rawPayload) {
    final payload = _normalizePayload(rawPayload);
    final roomId = _extractEventRoomId(payload);
    if (!_eventController.isClosed) {
      _eventController.add(
        VideoCallEvent(event: event, roomId: roomId, payload: payload),
      );
    }
  }

  Map<String, dynamic> _normalizePayload(dynamic rawPayload) {
    if (rawPayload is Map<String, dynamic>) {
      return rawPayload;
    }
    if (rawPayload is Map) {
      return rawPayload.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  String _extractEventRoomId(Map<String, dynamic> payload) {
    return TelephoneSessionService.extractFirstNonEmpty([
      payload['room_id'],
      payload['roomId'],
      payload['session_id'],
      TelephoneSessionService.nestedMap(payload, 'data')['room_id'],
      // Session events carry the whole room, whose id is the room id.
      payload['id'],
    ]);
  }
}
