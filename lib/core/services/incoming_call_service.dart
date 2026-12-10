import 'dart:async';

import 'package:flutter/widgets.dart';

import '../auth/auth_session.dart';
import 'call_tones.dart';
import 'chat_service.dart';
import 'native_call_service.dart';
import 'telephone_session_service.dart';
import 'video_session_service.dart';
import '../l10n/app_language.dart';

class IncomingCallInfo {
  const IncomingCallInfo({
    required this.roomId,
    required this.callerName,
    required this.callerAvatar,
    required this.isVideo,
  });

  final String roomId;
  final String callerName;
  final String callerAvatar;
  final bool isVideo;
}

class IncomingCallService {
  IncomingCallService._();

  static final IncomingCallService instance = IncomingCallService._();

  final StreamController<IncomingCallInfo?> _incomingCallController =
      StreamController<IncomingCallInfo?>.broadcast();

  Stream<IncomingCallInfo?> get incomingCallStream =>
      _incomingCallController.stream;

  // Cache peer info keyed by roomId so the overlay can display name/avatar
  // immediately without a separate network request.
  final Map<String, IncomingCallInfo> _sessionCache =
      <String, IncomingCallInfo>{};

  StreamSubscription<Map<String, dynamic>>? _notificationSub;
  StreamSubscription<TelephoneCallEvent>? _telephoneSub;
  StreamSubscription<VideoCallEvent>? _videoSub;
  Timer? _autoDeclineTimer;

  bool _initialized = false;

  /// Call once after [AuthSession] is restored (e.g. in main()).
  void initialize() {
    if (_initialized) return;
    _initialized = true;

    _notificationSub = ChatService.realtime.notificationActivityStream.listen(
      _handleNotificationActivity,
    );

    _telephoneSub = TelephoneSessionService.realtime.eventStream.listen(
      _handleTelephoneEvent,
    );

    _videoSub = VideoSessionService.realtime.eventStream.listen(
      _handleVideoEvent,
    );
  }

  void dispose() {
    _notificationSub?.cancel();
    _telephoneSub?.cancel();
    _videoSub?.cancel();
    _autoDeclineTimer?.cancel();
    _initialized = false;
  }

  // ─── Notification activity ────────────────────────────────────────────────

  void _handleNotificationActivity(Map<String, dynamic> payload) {
    final type = _stringValue(payload['type']);
    final roomId = _stringValue(payload['room_id'] ?? payload['id']);
    if (roomId.isEmpty) return;

    if (type == 'telephone_ringing' || type == 'video_ringing') {
      // The server sends this to the talent the moment a user calls. Join the
      // call room too, so answered, missed and cancelled calls close the overlay.
      final isVideo = type == 'video_ringing';
      final caller = payload['caller'];
      final callerMap = caller is Map ? caller : const {};
      final info = IncomingCallInfo(
        roomId: roomId,
        callerName: _stringValue(callerMap['display_name']).isNotEmpty
            ? _stringValue(callerMap['display_name'])
            : tr('User', 'Pengguna'),
        callerAvatar: _stringValue(callerMap['avatar_url']),
        isVideo: isVideo,
      );
      _sessionCache[roomId] = info;
      _subscribeToRoom(roomId, isVideo: isVideo);
      final left = ringTimeLeft(payload);
      _showIncoming(
        info,
        expiresAt: left == null ? null : DateTime.now().add(left),
      );
    } else if (type == 'telephone_room_created') {
      _subscribeToRoom(roomId, isVideo: false);
      unawaited(_cacheSessionPeer(roomId, isVideo: false));
    } else if (type == 'video_room_created') {
      _subscribeToRoom(roomId, isVideo: true);
      unawaited(_cacheSessionPeer(roomId, isVideo: true));
    }
  }

  void _subscribeToRoom(String roomId, {required bool isVideo}) {
    unawaited(
      (isVideo
              ? VideoSessionService.realtime.ensureRoomSubscription(roomId)
              : TelephoneSessionService.realtime.ensureRoomSubscription(roomId))
          .catchError((_) {}),
    );
  }

  Future<void> _cacheSessionPeer(String roomId, {required bool isVideo}) async {
    try {
      final session = isVideo
          ? await VideoSessionService.getSessionDetail(
              roomId,
              forceRefresh: true,
            )
          : await TelephoneSessionService.getSessionDetail(
              roomId,
              forceRefresh: true,
            );
      _sessionCache[roomId] = IncomingCallInfo(
        roomId: roomId,
        callerName: session.counterpartName.trim().isNotEmpty
            ? session.counterpartName
            : tr('User', 'Pengguna'),
        callerAvatar: session.counterpartAvatarUrl,
        isVideo: isVideo,
      );
    } catch (_) {
      // Non-fatal: overlay will still show with a generic name.
    }
  }

  // ─── Telephone events ─────────────────────────────────────────────────────

  void _handleTelephoneEvent(TelephoneCallEvent event) {
    switch (event.event) {
      case 'call_ringing':
        final info =
            _sessionCache[event.roomId] ??
            IncomingCallInfo(
              roomId: event.roomId,
              callerName: tr('User', 'Pengguna'),
              callerAvatar: '',
              isVideo: false,
            );
        _showIncoming(info);
      case 'call_accepted':
      case 'call_rejected':
      case 'call_missed':
      case 'call_reported':
      case 'call_ended':
      case 'call_auto_ended':
      case 'call_transaction_completed':
        _dismiss();
        unawaited(NativeCallService.dismiss(event.roomId));
    }
  }

  // ─── Video events ─────────────────────────────────────────────────────────

  void _handleVideoEvent(VideoCallEvent event) {
    switch (event.event) {
      case 'video_call_ringing':
        final info =
            _sessionCache[event.roomId] ??
            IncomingCallInfo(
              roomId: event.roomId,
              callerName: tr('User', 'Pengguna'),
              callerAvatar: '',
              isVideo: true,
            );
        _showIncoming(info);
      case 'video_call_accepted':
      case 'video_call_rejected':
      case 'video_call_missed':
      case 'video_call_reported':
      case 'video_call_ended':
      case 'video_call_auto_ended':
      case 'video_call_transaction_completed':
        _dismiss();
        unawaited(NativeCallService.dismiss(event.roomId));
    }
  }

  // ─── Overlay state ────────────────────────────────────────────────────────

  void _showIncoming(IncomingCallInfo info, {DateTime? expiresAt}) {
    // Only talents receive calls. The caller is in the same call room and gets
    // the same ringing event, which must not show them an incoming call.
    final role = AuthSession.instance.role?.trim().toLowerCase() ?? '';
    if (role != 'talent' || info.roomId.isEmpty) return;

    _autoDeclineTimer?.cancel();
    _incomingCallController.add(info);
    // In the background the phone's own call screen rings instead.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(CallTones.instance.play(CallTone.ringtone));
    }
    // The server marks the call missed after 45 seconds; close it then too.
    var timeout = const Duration(seconds: 45);
    if (expiresAt != null) {
      final left = expiresAt.difference(DateTime.now());
      if (left <= Duration.zero) {
        _dismiss();
        return;
      }
      if (left < timeout) timeout = left;
    }
    _autoDeclineTimer = Timer(timeout, _dismiss);
  }

  /// Closes the in-app incoming call, e.g. when it was answered elsewhere.
  void dismiss() => _dismiss();

  void _dismiss() {
    _autoDeclineTimer?.cancel();
    _autoDeclineTimer = null;
    _incomingCallController.add(null);
    if (CallTones.instance.current == CallTone.ringtone) {
      unawaited(CallTones.instance.stop());
    }
  }

  // ─── Accept / Reject actions ──────────────────────────────────────────────

  /// Accept the incoming call. Navigates to the session screen using
  /// [navigatorKey]. Returns false if navigation context is unavailable.
  Future<bool> acceptCall(
    IncomingCallInfo info,
    GlobalKey<NavigatorState> navigatorKey,
  ) async {
    _dismiss();
    unawaited(NativeCallService.dismiss(info.roomId));
    final navigator = navigatorKey.currentState;
    if (navigator == null) return false;

    try {
      if (info.isVideo) {
        await VideoSessionService.accept(info.roomId);
      } else {
        await TelephoneSessionService.accept(info.roomId);
      }
    } catch (_) {
      // Best effort — navigate anyway so talent can see the live screen.
    }

    if (info.isVideo) {
      await navigator.pushNamed(
        '/incoming-video-session',
        arguments: {
          'roomId': info.roomId,
          'peerName': info.callerName,
          'peerAvatar': info.callerAvatar,
        },
      );
    } else {
      await navigator.pushNamed(
        '/incoming-phone-session',
        arguments: {
          'roomId': info.roomId,
          'peerName': info.callerName,
          'peerAvatar': info.callerAvatar,
        },
      );
    }
    return true;
  }

  /// Reject the incoming call silently.
  Future<void> rejectCall(IncomingCallInfo info) async {
    _dismiss();
    unawaited(NativeCallService.dismiss(info.roomId));
    try {
      if (info.isVideo) {
        await VideoSessionService.reject(info.roomId);
      } else {
        await TelephoneSessionService.reject(info.roomId);
      }
    } catch (_) {
      // Silently ignore rejection errors.
    }
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────

  static String _stringValue(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }
}
