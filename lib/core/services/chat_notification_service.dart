import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';
import '../../main.dart';
import 'api_client.dart';
import 'chat_service.dart';
import 'native_call_service.dart';
import '../../screens/shared/meet_booking_detail.dart';
import '../../screens/talent/talent_agency_screen.dart';
import '../../screens/talent/talent_ui_shared.dart';
import '../../screens/user/user_ui_shared.dart';
import '../l10n/app_language.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase config might not be present yet in local development.
  }
  final type = message.data['type']?.toString() ?? '';
  if (ChatNotificationService.chatPushTypes.contains(type)) {
    // The message reached this phone: the sender sees two grey ticks.
    try {
      if (!AuthSession.instance.isAuthenticated) {
        await AuthSession.instance.restore();
      }
      if (AuthSession.instance.isAuthenticated) {
        await ChatService.markDelivered(
          roomId: message.data['room_id']?.toString(),
        );
      }
    } catch (_) {
      // Opening the app marks it delivered as well.
    }
    return;
  }
  await handleCallPush(message.data);
}

/// Calls arrive as data-only pushes, so the app shows the phone's own
/// incoming call screen even while it is closed, like WhatsApp.
Future<void> handleCallPush(Map<String, dynamic> data) async {
  // Android rings and stops calls in its own code (CallPushReceiver).
  if (NativeCallService.ringsNatively) {
    return;
  }
  try {
    final type = data['type']?.toString() ?? '';
    if (type == 'incoming_call_cancelled') {
      await NativeCallService.dismiss(data['room_id']?.toString() ?? '');
      return;
    }
    final call = NativeIncomingCall.fromPush(data);
    if (call != null) {
      await NativeCallService.showIncoming(call);
    }
  } catch (error, stackTrace) {
    developer.log(
      'Showing the incoming call failed',
      name: 'chat-push',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

class ChatNotificationService {
  ChatNotificationService._();

  static final ChatNotificationService instance = ChatNotificationService._();

  /// A chat to open once the Activity list has it (from a notification tap).
  static final ValueNotifier<String?> pendingChatRoom = ValueNotifier<String?>(
    null,
  );
  static const _pushTokenKey = 'push.fcm_token';
  static const _deviceIdKey = 'push.device_id';

  static const AndroidNotificationChannel _chatChannel =
      AndroidNotificationChannel(
        'chat_messages',
        'Chat Messages',
        description: 'Notifikasi untuk pesan chat masuk.',
        importance: Importance.high,
      );

  /// Everything else: bookings, earnings, reports. The server names these
  /// two channels in its pushes, so they pop up even while the app is closed.
  static const AndroidNotificationChannel _updatesChannel =
      AndroidNotificationChannel(
        'kongja_updates',
        'Aktivitas Kongja',
        description: 'Booking, pendapatan dan info penting lainnya.',
        importance: Importance.high,
      );

  /// Push types of the chat channel; the same list as on the server.
  static const Set<String> chatPushTypes = {
    'chat_message_created',
    'chat_room_activated',
    'chat_room_created',
    'chat_room_reactivated',
  };

  /// Pushes the app handles on its own call screens.
  static const Set<String> callPushTypes = {
    'telephone_ringing',
    'video_ringing',
    'incoming_call_cancelled',
  };

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<ChatMessageData>? _messageSubscription;
  StreamSubscription<String>? _pushTokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _pushOpenSubscription;
  StreamSubscription<RemoteMessage>? _pushForegroundSubscription;
  String _activeRoomId = '';
  bool _initialized = false;
  bool _pushInitialized = false;
  int _notificationId = 0;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_stat_kongja',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _localNotifications.initialize(
      const InitializationSettings(android: androidSettings, iOS: iosSettings),
      onDidReceiveNotificationResponse: _handleNotificationTap,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_chatChannel);
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_updatesChannel);

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);

    _messageSubscription = ChatService.realtime.messageStream.listen(
      _handleIncomingMessage,
    );

    await _initializePushNotifications();
    _initialized = true;
  }

  Future<void> refreshPushRegistration() async {
    if (!_pushInitialized || !AuthSession.instance.isAuthenticated) {
      return;
    }

    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.trim().isEmpty) {
        return;
      }

      await _storePushToken(token);
      await _registerPushToken(token);
    } catch (error, stackTrace) {
      developer.log(
        'Failed to refresh push token registration',
        name: 'chat-push',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> revokePushRegistration() async {
    final storedToken = await _readStoredPushToken();
    if (storedToken.isEmpty) {
      return;
    }

    try {
      final deviceId = await _deviceId();
      await ApiClient.postJson(
        '/devices/token/revoke',
        body: {'token': storedToken, 'device_id': deviceId},
        authorized: true,
      );
    } catch (error, stackTrace) {
      developer.log(
        'Failed to revoke push token registration',
        name: 'chat-push',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void setActiveRoom(String roomId) {
    _activeRoomId = roomId.trim();
  }

  void clearActiveRoom(String roomId) {
    if (_activeRoomId == roomId.trim()) {
      _activeRoomId = '';
    }
  }

  void dispose() {
    _messageSubscription?.cancel();
    _pushTokenRefreshSubscription?.cancel();
    _pushOpenSubscription?.cancel();
    _pushForegroundSubscription?.cancel();
    _pushForegroundSubscription = null;
    _messageSubscription = null;
    _pushTokenRefreshSubscription = null;
    _pushOpenSubscription = null;
    _initialized = false;
    _pushInitialized = false;
  }

  Future<void> _initializePushNotifications() async {
    if (Platform.isIOS || Platform.isMacOS) {
      developer.log(
        'Apple push notifications are temporarily disabled for local signing.',
        name: 'chat-push',
      );
      return;
    }

    try {
      await Firebase.initializeApp();
    } catch (error, stackTrace) {
      developer.log(
        'Firebase push initialization skipped',
        name: 'chat-push',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    NativeCallService.onPushOpened = openFromPushData;

    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      developer.log('Push notification permission denied', name: 'chat-push');
    }

    if (Platform.isIOS || Platform.isMacOS) {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: false,
            badge: true,
            sound: false,
          );
    }

    _pushTokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh
        .listen((String token) async {
          await _storePushToken(token);
          if (!AuthSession.instance.isAuthenticated) {
            return;
          }
          await _registerPushToken(token);
        });

    _pushOpenSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _handleRemoteMessageOpened,
    );
    // Android does not show pushes while the app is open; show them here.
    _pushForegroundSubscription = FirebaseMessaging.onMessage.listen(
      _handleForegroundPush,
    );

    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      _handleRemoteMessageOpened(initialMessage);
    }

    _pushInitialized = true;
    await refreshPushRegistration();
  }

  Future<void> _handleIncomingMessage(ChatMessageData message) async {
    final roomId = message.roomId.trim();
    if (roomId.isEmpty || roomId == _activeRoomId) {
      return;
    }

    if (ChatService.isMessageFromCurrentActor(
      message,
      counterpartAccountId: '',
    )) {
      return;
    }

    final role = AuthSession.instance.role?.trim().toLowerCase();
    final title = role == 'talent'
        ? tr('New message from a user', 'Pesan baru dari pengguna')
        : tr('New message', 'Pesan baru');
    final routeName = role == 'talent' ? '/talent-messages' : '/messages';

    // Same id and tag as the push of this message, so the phone shows it once.
    await _localNotifications.show(
      message.id.isEmpty ? _notificationId++ : 0,
      title,
      message.text,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _chatChannel.id,
          _chatChannel.name,
          channelDescription: _chatChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          tag: message.id.isEmpty ? null : message.id,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: '$routeName|$roomId',
    );
  }

  Future<void> _registerPushToken(String token) async {
    final trimmedToken = token.trim();
    if (trimmedToken.isEmpty || !AuthSession.instance.isAuthenticated) {
      return;
    }

    final packageInfo = await PackageInfo.fromPlatform();
    final deviceId = await _deviceId();
    await ApiClient.postJson(
      '/devices/token',
      body: {
        'token': trimmedToken,
        'platform': _platformName(),
        'device_id': deviceId,
        'app_version': '${packageInfo.version}+${packageInfo.buildNumber}',
        'provider': 'fcm',
      },
      authorized: true,
    );
  }

  Future<void> _storePushToken(String token) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_pushTokenKey, token.trim());
  }

  Future<String> _readStoredPushToken() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_pushTokenKey)?.trim() ?? '';
  }

  Future<String> _deviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final existingDeviceId = preferences.getString(_deviceIdKey)?.trim() ?? '';
    if (existingDeviceId.isNotEmpty) {
      return existingDeviceId;
    }

    final random = Random.secure();
    final generatedDeviceId = [
      Platform.operatingSystem,
      DateTime.now().millisecondsSinceEpoch.toString(),
      random.nextInt(1 << 32).toRadixString(16),
    ].join('-');

    await preferences.setString(_deviceIdKey, generatedDeviceId);
    return generatedDeviceId;
  }

  String _platformName() {
    if (Platform.isAndroid) {
      return 'android';
    }
    if (Platform.isIOS) {
      return 'ios';
    }
    if (Platform.isMacOS) {
      return 'macos';
    }
    return Platform.operatingSystem;
  }

  Future<void> _handleForegroundPush(RemoteMessage message) async {
    final data = message.data;
    final type = data['type']?.toString() ?? '';
    if (callPushTypes.contains(type)) {
      return;
    }
    final roomId = data['room_id']?.toString().trim() ?? '';
    final isChat = chatPushTypes.contains(type);
    if (isChat && roomId.isNotEmpty && roomId == _activeRoomId) {
      // That chat is open on screen already.
      return;
    }
    // Android pushes are data only, with the text inside.
    final title =
        message.notification?.title ?? data['title']?.toString() ?? 'Kongja';
    final body =
        message.notification?.body ??
        data['body']?.toString() ??
        data['preview_text']?.toString() ??
        '';
    final channel = isChat ? _chatChannel : _updatesChannel;
    final messageId = data['message_id']?.toString().trim() ?? '';
    final role = AuthSession.instance.role?.trim().toLowerCase();
    final bookingId = data['booking_id']?.toString().trim() ?? '';
    final routeName = agencyPushTypes.contains(type)
        ? _agencyPayload
        : type == _tierChangedType
        ? '/talent-home'
        : type.startsWith('meet_booking_')
        ? '$_bookingPayload$bookingId'
        : role == 'talent'
        ? '/talent-messages'
        : '/messages';

    await _localNotifications.show(
      messageId.isEmpty ? _notificationId++ : 0,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          tag: messageId.isEmpty ? null : messageId,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: '$routeName|$roomId',
    );
  }

  void _handleRemoteMessageOpened(RemoteMessage message) =>
      openFromPushData(message.data);

  /// A tapped push notification, also one shown by the Android code.
  void openFromPushData(Map<String, dynamic> data) {
    final type = data['type']?.toString() ?? '';
    if (type == 'telephone_ringing' ||
        type == 'video_ringing' ||
        type == 'incoming_call_cancelled') {
      return;
    }
    if (agencyPushTypes.contains(type)) {
      _openAgencyScreen();
      return;
    }
    if (type == _tierChangedType) {
      _navigateToRoute('/talent-home');
      return;
    }
    if (type.startsWith('meet_booking_')) {
      // Android's own notification carries the booking id as room_id.
      final bookingId =
          (data['booking_id'] ?? data['room_id'])?.toString().trim() ?? '';
      openMeetBookingFromPush(bookingId);
      return;
    }
    final roomId = data['room_id']?.toString().trim() ?? '';
    final role = AuthSession.instance.role?.trim().toLowerCase();
    final routeName = role == 'talent' ? '/talent-messages' : '/messages';
    _navigateToRoute(routeName, roomId: roomId);
  }

  /// Pushes about the talent's agency open the "Agency saya" screen.
  static const agencyPushTypes = {
    'agency_invitation_received',
    'agency_member_removed',
    'agency_request_decided',
  };

  void _openAgencyScreen({int attempt = 0}) {
    final navigator = MyApp.navigatorKey.currentState;
    if (navigator == null) {
      if (attempt < 50) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _openAgencyScreen(attempt: attempt + 1),
        );
      }
      return;
    }
    if (AuthSession.instance.role?.trim().toLowerCase() != 'talent') {
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    talentTabRouteNotifier.value = '/talent-settings';
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const TalentAgencyScreen()),
    );
  }

  void _handleNotificationTap(NotificationResponse response) {
    final payload = response.payload?.trim() ?? '';
    if (payload.isEmpty) {
      return;
    }

    final separatorIndex = payload.indexOf('|');
    final routeName = separatorIndex >= 0
        ? payload.substring(0, separatorIndex)
        : payload;
    final roomId = separatorIndex >= 0
        ? payload.substring(separatorIndex + 1).trim()
        : '';
    if (routeName == _agencyPayload) {
      _openAgencyScreen();
      return;
    }
    if (routeName.startsWith(_bookingPayload)) {
      openMeetBookingFromPush(routeName.substring(_bookingPayload.length));
      return;
    }
    _navigateToRoute(routeName, roomId: roomId);
  }

  static const _agencyPayload = 'agency';

  /// The talent's tier changed: opens Home, where the tier is shown.
  static const _tierChangedType = 'talent_level_changed';

  /// A booking notification: `booking:<id>`.
  static const _bookingPayload = 'booking:';

  /// Goes to the Activity tab and, for a chat, opens that chat. When the app
  /// was just started by the tap, this waits until the screens are built.
  void _navigateToRoute(
    String routeName, {
    String roomId = '',
    int attempt = 0,
  }) {
    final navigator = MyApp.navigatorKey.currentState;
    if (navigator == null) {
      if (attempt < 50) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) =>
              _navigateToRoute(routeName, roomId: roomId, attempt: attempt + 1),
        );
      }
      return;
    }

    if (roomId.isNotEmpty) {
      pendingChatRoom.value = roomId;
    }
    // Back to the tab screen, then switch tab: pushing another tab screen
    // would build a second Activity list.
    navigator.popUntil((route) => route.isFirst);
    if (routeName == '/talent-messages' || routeName == '/talent-home') {
      talentTabRouteNotifier.value = routeName;
    } else {
      userTabRouteNotifier.value = '/messages';
    }
  }
}
