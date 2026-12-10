import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';
import '../config/api_config.dart';
import 'telephone_session_service.dart';
import 'video_session_service.dart';
import '../l10n/app_language.dart';

/// An incoming call taken from a push message.
class NativeIncomingCall {
  const NativeIncomingCall({
    required this.roomId,
    required this.isVideo,
    required this.callerName,
    required this.callerAvatar,
    required this.ringFor,
  });

  final String roomId;
  final bool isVideo;
  final String callerName;
  final String callerAvatar;

  /// How long the phone should ring before it counts as missed.
  final Duration ringFor;

  static const Duration defaultRing = Duration(seconds: 45);

  /// A fake call from the "Tes panggilan masuk" button in the settings.
  bool get isTest => isTestCallRoom(roomId);

  /// Reads the `telephone_ringing` / `video_ringing` push data. Returns null
  /// for any other message.
  static NativeIncomingCall? fromPush(
    Map<String, dynamic> data, {
    DateTime? now,
  }) {
    final type = data['type']?.toString() ?? '';
    if (type != 'telephone_ringing' && type != 'video_ringing') {
      return null;
    }
    final roomId = data['room_id']?.toString().trim() ?? '';
    if (roomId.isEmpty) {
      return null;
    }

    // Objects arrive as JSON text in push data.
    var caller = data['caller'];
    if (caller is String && caller.trim().startsWith('{')) {
      try {
        caller = jsonDecode(caller);
      } on FormatException {
        caller = null;
      }
    }
    final callerMap = caller is Map ? caller : const {};
    final name = callerMap['display_name']?.toString().trim() ?? '';

    final left = ringTimeLeft(data, now: now);
    if (left != null && left <= Duration.zero) {
      return null;
    }
    final ringFor = left == null || left > defaultRing ? defaultRing : left;

    return NativeIncomingCall(
      roomId: roomId,
      isVideo: type == 'video_ringing',
      callerName: name.isEmpty ? tr('User', 'Pengguna') : name,
      callerAvatar: callerMap['avatar_url']?.toString().trim() ?? '',
      ringFor: ringFor,
    );
  }
}

/// Room ids of fake calls sent by the call test.
bool isTestCallRoom(String roomId) => roomId.startsWith('test-');

/// How long a call push may still ring.
///
/// Uses the seconds the server counted, because a phone clock can be minutes
/// off; with an older server, corrects `ring_expires_at` by the difference
/// between `server_time` and this phone's clock. Null when unknown.
Duration? ringTimeLeft(Map<String, dynamic> data, {DateTime? now}) {
  final seconds = num.tryParse(
    data['ring_remaining_seconds']?.toString() ?? '',
  );
  if (seconds != null) {
    return Duration(milliseconds: (seconds * 1000).round());
  }
  final expiresAt = DateTime.tryParse(
    data['ring_expires_at']?.toString() ?? '',
  );
  if (expiresAt == null) {
    return null;
  }
  final serverNow = DateTime.tryParse(data['server_time']?.toString() ?? '');
  return expiresAt.difference(serverNow ?? now ?? DateTime.now());
}

/// The phone's own full-screen incoming call (like WhatsApp), shown from a
/// push message while the app is closed or in the background. Android only:
/// iOS needs VoIP push (PushKit), which the server does not send yet.
///
/// On Android the ringing is done in Android code (`CallPushReceiver`),
/// straight from the push without starting Flutter, so it also works while
/// the app is closed. Flutter only opens the call once it is answered.
class NativeCallService {
  NativeCallService._();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Android rings calls itself; the Flutter push handler leaves them alone.
  static bool get ringsNatively => isSupported;

  static const MethodChannel _channel = MethodChannel('kongja/incoming_call');

  /// Where the Android decline button sends its request.
  static const String apiBaseUrlKey = 'native.api_base_url';

  /// Opens the call screen after the call is answered. Set by the app.
  static void Function(
    String roomId, {
    required bool isVideo,
    String peerName,
    String peerAvatar,
  })?
  onAnswered;

  /// Opens what a tapped message or booking notification is about. Set by
  /// the app.
  static void Function(Map<String, dynamic> data)? onPushOpened;

  static final Set<String> _handled = <String>{};
  static StreamSubscription<CallEvent?>? _events;

  /// Shows the incoming call. Safe to call from the background push handler.
  static Future<void> showIncoming(NativeIncomingCall call) async {
    if (!isSupported) {
      return;
    }
    await FlutterCallkitIncoming.showCallkitIncoming(
      CallKitParams(
        id: call.roomId,
        nameCaller: call.callerName,
        appName: 'Kongja',
        avatar: call.callerAvatar.isEmpty ? null : call.callerAvatar,
        handle: call.isVideo
            ? tr('Kongja video call', 'Panggilan video Kongja')
            : tr('Kongja voice call', 'Panggilan suara Kongja'),
        type: call.isVideo ? 1 : 0,
        duration: call.ringFor.inMilliseconds,
        extra: <String, dynamic>{
          'room_id': call.roomId,
          'is_video': call.isVideo,
          'caller_name': call.callerName,
          'caller_avatar': call.callerAvatar,
        },
        missedCallNotification: NotificationParams(
          showNotification: true,
          isShowCallback: false,
          subtitle: tr('Missed call', 'Panggilan tak terjawab'),
        ),
        callingNotification: const NotificationParams(showNotification: false),
        android: AndroidParams(
          isCustomNotification: true,
          isShowLogo: false,
          ringtonePath: 'system_ringtone_default',
          backgroundColor: '#11192A',
          actionColor: '#18B26A',
          textColor: '#ffffff',
          incomingCallNotificationChannelName: tr(
            'Incoming call',
            'Panggilan masuk',
          ),
          missedCallNotificationChannelName: tr(
            'Missed call',
            'Panggilan tak terjawab',
          ),
          isShowFullLockedScreen: true,
          isImportant: true,
          isShowCallID: false,
          textAccept: tr('Answer', 'Angkat'),
          textDecline: tr('Decline', 'Tolak'),
        ),
      ),
    );
  }

  /// Stops the ringing (answered elsewhere, cancelled or missed).
  static Future<void> dismiss(String roomId) async {
    if (!isSupported || roomId.isEmpty) {
      return;
    }
    _handled.add(roomId);
    try {
      await _channel.invokeMethod<bool>('dismiss', {'room_id': roomId});
    } catch (_) {
      // Not in the app's own engine (e.g. a background isolate).
    }
    try {
      await FlutterCallkitIncoming.endCall(roomId);
    } catch (_) {
      // Nothing was showing.
    }
  }

  /// Clears any incoming call screen, e.g. on logout.
  static Future<void> endAll() async {
    if (!isSupported) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('dismissAll');
    } catch (_) {}
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}
  }

  /// Call once at app start: handles answer and decline from the call screen,
  /// including an answer that started the app.
  static Future<void> initialize() async {
    if (!isSupported || _events != null) {
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(apiBaseUrlKey, ApiConfig.baseUrl);
    } catch (_) {}

    // Answered on the Android incoming call screen.
    _channel.setMethodCallHandler((methodCall) async {
      final arguments = methodCall.arguments;
      if (arguments is! Map) {
        return null;
      }
      final data = Map<String, dynamic>.from(arguments);
      switch (methodCall.method) {
        case 'answered':
          _answerNative(data);
        case 'openedPush':
          onPushOpened?.call(data);
      }
      return null;
    });
    try {
      final answered = await _channel.invokeMethod<Object?>('takeAnswered');
      if (answered is Map) {
        _answerNative(Map<String, dynamic>.from(answered));
      }
    } catch (error) {
      developer.log('Reading the answered call failed', error: error);
    }
    // A message notification tapped while the app was closed.
    try {
      final opened = await _channel.invokeMethod<Object?>('takeOpenedPush');
      if (opened is Map) {
        onPushOpened?.call(Map<String, dynamic>.from(opened));
      }
    } catch (error) {
      developer.log('Reading the opened notification failed', error: error);
    }

    try {
      await FlutterCallkitIncoming.onBackgroundMessage(backgroundEvent);
    } catch (error) {
      developer.log('Call background handler not registered', error: error);
    }
    _events = FlutterCallkitIncoming.onEvent.listen((event) {
      switch (event) {
        case CallEventActionCallAccept(:final callKitParams):
          _answer(callKitParams);
        case CallEventActionCallDecline(:final callKitParams):
          unawaited(_decline(callKitParams));
        default:
          break;
      }
    });

    // Answered while the app was closed: the app was started for it.
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        if (call.isAccepted) {
          _answer(call);
        }
      }
    } catch (error) {
      developer.log('Reading active calls failed', error: error);
    }
  }

  static void _answer(CallKitParams params) {
    final extra = params.extra ?? const <String, dynamic>{};
    _answerRoom(
      roomId: extra['room_id']?.toString() ?? params.id,
      isVideo: extra['is_video'] == true || extra['is_video'] == 'true',
      callerName: extra['caller_name']?.toString() ?? '',
      callerAvatar: extra['caller_avatar']?.toString() ?? '',
    );
  }

  static void _answerNative(Map<String, dynamic> data) {
    _answerRoom(
      roomId: data['room_id']?.toString() ?? '',
      isVideo: data['is_video'] == true,
      callerName: data['caller_name']?.toString() ?? '',
      callerAvatar: data['caller_avatar']?.toString() ?? '',
    );
  }

  static void _answerRoom({
    required String roomId,
    required bool isVideo,
    required String callerName,
    required String callerAvatar,
  }) {
    if (roomId.isEmpty || _handled.contains(roomId)) {
      return;
    }
    _handled.add(roomId);

    if (isTestCallRoom(roomId)) {
      // The test only checks that the phone rings; there is no call.
      unawaited(FlutterCallkitIncoming.endCall(roomId).catchError((_) {}));
      return;
    }

    unawaited(() async {
      try {
        if (isVideo) {
          await VideoSessionService.accept(roomId);
        } else {
          await TelephoneSessionService.accept(roomId);
        }
      } catch (error) {
        // The call screen shows the real state, so open it anyway.
        developer.log('Answering $roomId failed', error: error);
      }
      // The call goes on in the app's own screen.
      try {
        await FlutterCallkitIncoming.endCall(roomId);
      } catch (_) {}
    }());

    // Wait for the first frame when the app was just started by the answer.
    void open() {
      final handler = onAnswered;
      if (handler == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => open());
        return;
      }
      handler(
        roomId,
        isVideo: isVideo,
        peerName: callerName,
        peerAvatar: callerAvatar,
      );
    }

    open();
  }

  /// Declining works from the background too, so restore the login first.
  static Future<void> _decline(CallKitParams params) async {
    final extra = params.extra ?? const <String, dynamic>{};
    final roomId = extra['room_id']?.toString() ?? params.id;
    if (roomId.isEmpty || _handled.contains(roomId)) {
      return;
    }
    _handled.add(roomId);
    if (isTestCallRoom(roomId)) {
      return;
    }
    final isVideo = extra['is_video'] == true || extra['is_video'] == 'true';
    try {
      if (!AuthSession.instance.isAuthenticated) {
        await AuthSession.instance.restore();
      }
      if (isVideo) {
        await VideoSessionService.reject(roomId);
      } else {
        await TelephoneSessionService.reject(roomId);
      }
    } catch (error) {
      // The server marks it missed after the ring time anyway.
      developer.log('Declining $roomId failed', error: error);
    }
  }

  /// Decline pressed while the app was closed.
  @pragma('vm:entry-point')
  static Future<void> backgroundEvent(CallEvent event) async {
    if (event case CallEventActionCallDecline(:final callKitParams)) {
      await _decline(callKitParams);
    }
  }
}
