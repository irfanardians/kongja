import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'api_client.dart';
import 'background_permissions.dart';
import 'chat_notification_service.dart';

/// One link of the chain a call goes through to ring a closed app.
class CallTestCheck {
  const CallTestCheck({required this.label, required this.ok, this.fix});

  final String label;

  /// Null when it could not be checked.
  final bool? ok;

  /// What to do when it is not ok.
  final String? fix;
}

class CallTestReport {
  const CallTestReport({
    required this.checks,
    required this.scheduled,
    this.delaySeconds,
    this.lastResult,
  });

  final List<CallTestCheck> checks;

  /// The server will send the fake call after [delaySeconds].
  final bool scheduled;
  final int? delaySeconds;

  /// What the previous test did on the server, e.g. "Terkirim ke 1 HP".
  final String? lastResult;

  bool get allOk => checks.every((check) => check.ok != false);

  /// Reads the answer of `POST /devices/test-call`.
  static CallTestReport fromServer(
    Map<String, dynamic> data, {
    required List<CallTestCheck> phoneChecks,
  }) {
    final pushEnabled = data['push_enabled'] == true;
    final firebaseReady = data['firebase_ready'] == true;
    final devices = (data['active_devices'] as num?)?.toInt() ?? 0;
    final registered = data['this_device_registered'];
    return CallTestReport(
      checks: [
        ...phoneChecks,
        CallTestCheck(
          label: 'Server mengirim push',
          ok: pushEnabled && firebaseReady,
          fix: !pushEnabled
              ? 'Di server, set PUSH_ENABLED=true lalu restart backend.'
              : 'Kredensial FCM di .env server belum lengkap atau salah '
                    '(FCM_PROJECT_ID, FCM_CLIENT_EMAIL, FCM_PRIVATE_KEY).',
        ),
        CallTestCheck(
          label: 'HP ini terdaftar di server',
          ok: registered is bool ? registered : devices > 0,
          fix: 'Logout lalu login lagi di HP ini, pastikan internet aktif.',
        ),
      ],
      scheduled: data['scheduled'] == true,
      delaySeconds: (data['delay_seconds'] as num?)?.toInt(),
      lastResult: describeLastResult(data['last_result']),
    );
  }

  static String? describeLastResult(Object? result) {
    if (result is! Map) {
      return null;
    }
    final ok = (result['success_count'] as num?)?.toInt() ?? 0;
    final failed = (result['failure_count'] as num?)?.toInt() ?? 0;
    final codes = result['error_codes'];
    final errors = codes is List && codes.isNotEmpty
        ? ' (${codes.join(', ')})'
        : '';
    return switch (result['outcome']) {
      'sent' =>
        'Tes terakhir: push diterima FCM untuk $ok HP'
            '${failed > 0 ? ', gagal $failed$errors' : ''}.',
      'push_disabled' => 'Tes terakhir: push mati di server.',
      'no_active_device_tokens' => 'Tes terakhir: tidak ada HP terdaftar.',
      _ => 'Tes terakhir gagal$errors.',
    };
  }
}

/// The "Tes panggilan masuk" button: checks every link and asks the server
/// for a fake call, so the talent can close the app and see it ring.
class CallTestService {
  CallTestService._();

  static const int delaySeconds = 10;

  static Future<CallTestReport> run() async {
    final messaging = FirebaseMessaging.instance;

    final permissions = await BackgroundPermissions.check();
    final fullScreen = permissions.fullScreenCalls;

    // Register the token again first: a stale one is a common cause.
    await ChatNotificationService.instance.refreshPushRegistration();
    final token = await messaging.getToken();

    final phoneChecks = [
      CallTestCheck(
        label: 'Izin notifikasi',
        ok: permissions.notificationsWork,
        fix: permissions.notifications
            ? 'Kategori dimatikan: ${permissions.blockedChannels.join(', ')}. '
                  'Aktifkan di Pengaturan HP > Aplikasi > Kongja > Notifikasi.'
            : 'Buka Pengaturan HP > Aplikasi > Kongja > Notifikasi, aktifkan.',
      ),
      CallTestCheck(
        label: 'Izin layar panggilan penuh',
        ok: fullScreen,
        fix: 'Izinkan "notifikasi layar penuh" untuk Kongja.',
      ),
      CallTestCheck(
        label: 'Token push HP',
        ok: token != null && token.isNotEmpty,
        fix: 'Pastikan Google Play Services aktif dan HP terhubung internet.',
      ),
    ];

    final response = await ApiClient.postJson(
      '/devices/test-call',
      body: {
        if (token != null && token.isNotEmpty) 'token': token,
        'delay_seconds': delaySeconds,
      },
      authorized: true,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        response.statusCode == 404
            ? 'Server belum punya fitur tes panggilan. Update backend dulu.'
            : 'Tes gagal, server membalas ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
    final data = decoded is Map && decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : <String, dynamic>{};
    return CallTestReport.fromServer(data, phoneChecks: phoneChecks);
  }

  static Future<void> askFullScreenPermission() =>
      BackgroundPermissions.requestFullScreenCalls();
}
