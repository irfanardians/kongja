import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_language.dart';

/// Brands that stop closed apps unless "Autostart" is on.
const Set<String> autostartBrands = {
  'xiaomi', 'redmi', 'poco', //
  'oppo', 'realme', 'oneplus', //
  'vivo', 'iqoo', //
  'huawei', 'honor', //
  'asus', 'letv', 'meizu', 'tecno', 'infinix', 'itel',
};

/// What the phone allows the app, so calls and messages reach it while it
/// is closed.
@immutable
class BackgroundPermissionStatus {
  const BackgroundPermissionStatus({
    required this.notifications,
    required this.fullScreenCalls,
    required this.batteryUnrestricted,
    required this.manufacturer,
    this.blockedChannels = const [],
    this.overlay,
  });

  /// Android's "Allow notifications" for Kongja.
  final bool notifications;

  /// Kongja notification categories switched off in the phone settings,
  /// e.g. "Chat Messages".
  final List<String> blockedChannels;

  /// Null when it cannot be checked (Android 13 and older allow it anyway).
  final bool? fullScreenCalls;

  /// "Display over other apps": an incoming call opens its screen at once.
  /// Null when unknown.
  final bool? overlay;
  final bool batteryUnrestricted;
  final String manufacturer;

  bool get needsAutostart => autostartBrands.contains(manufacturer);

  /// Notifications show at all, in every Kongja category.
  bool get notificationsWork => notifications && blockedChannels.isEmpty;

  /// Without these nothing shows or rings: asked again on every start.
  bool criticalMissingFor({required bool receivesCalls}) =>
      !notificationsWork || (receivesCalls && fullScreenCalls == false);

  /// Whether something the app can check is still missing.
  bool missingFor({required bool receivesCalls}) =>
      criticalMissingFor(receivesCalls: receivesCalls) ||
      !batteryUnrestricted ||
      (receivesCalls && overlay == false);

  /// The brand's name for the Autostart page, for the hint text.
  String get autostartHint => switch (manufacturer) {
    'xiaomi' || 'redmi' || 'poco' => tr(
      'Turn on "Autostart", then under "Other permissions" turn on "Display pop-up windows while running in the background" and "Show on lock screen".',
      'Aktifkan "Mulai otomatis", lalu di "Izin lainnya" aktifkan "Tampilkan '
          'jendela pop-up saat berjalan di latar belakang" dan "Tampilkan di '
          'layar kunci".',
    ),
    'oppo' || 'realme' || 'oneplus' => tr(
      'Turn on "Allow auto-launch" and "Allow background activity".',
      'Aktifkan "Izinkan mulai otomatis" dan "Izinkan aktivitas latar '
          'belakang".',
    ),
    'vivo' || 'iqoo' => tr(
      'Turn on "Autostart", then under Settings > Battery > High background power consumption, turn on Kongja.',
      'Aktifkan "Mulai otomatis", lalu di Pengaturan > Baterai > Konsumsi daya '
          'latar belakang tinggi, aktifkan Kongja.',
    ),
    'huawei' || 'honor' => tr(
      'Under "App launch", set Kongja to "Manage manually" and turn everything on.',
      'Di "Peluncuran aplikasi", atur Kongja ke "Kelola manual" dan aktifkan '
          'semuanya.',
    ),
    _ => tr(
      'Allow autostart / background activity for Kongja.',
      'Aktifkan izin mulai otomatis / aktivitas latar belakang untuk Kongja.',
    ),
  };
}

class BackgroundPermissions {
  BackgroundPermissions._();

  static const MethodChannel _channel = MethodChannel('kongja/system');
  static const String _shownKey = 'permissions.background_setup_shown_v1';

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<BackgroundPermissionStatus> check() async {
    var notifications = true;
    var blocked = const <String>[];
    bool? fullScreen;
    bool? overlay;
    var battery = true;
    var manufacturer = '';
    if (isSupported) {
      try {
        final status = await _channel.invokeMethod<Map<Object?, Object?>>(
          'notificationStatus',
        );
        if (status != null) {
          notifications = status['enabled'] != false;
          final channels = status['blocked_channels'];
          blocked = [
            if (channels is List)
              for (final name in channels) name.toString(),
          ];
          fullScreen = status['full_screen'] as bool?;
          overlay = status['overlay'] as bool?;
        }
      } catch (error) {
        developer.log('Notification state unknown', error: error);
      }
      try {
        battery =
            await _channel.invokeMethod<bool>(
              'isIgnoringBatteryOptimizations',
            ) ??
            true;
        manufacturer =
            (await _channel.invokeMethod<String>('manufacturer')) ?? '';
      } catch (error) {
        developer.log('Background state unknown', error: error);
      }
    }

    return BackgroundPermissionStatus(
      notifications: notifications,
      blockedChannels: blocked,
      fullScreenCalls: fullScreen,
      overlay: overlay,
      batteryUnrestricted: battery,
      manufacturer: manufacturer.toLowerCase(),
    );
  }

  /// Android's "Allow notifications?" dialog; the settings page once the
  /// user refused it for good.
  static Future<void> requestNotifications() => _invoke('requestNotifications');

  /// The phone's notification page for Kongja, to switch categories on.
  static Future<void> openNotificationSettings() =>
      _invoke('openNotificationSettings');

  static Future<void> requestFullScreenCalls() =>
      _invoke('requestFullScreenIntent');

  static Future<void> requestOverlay() => _invoke('requestOverlay');

  static Future<void> requestBatteryUnrestricted() =>
      _invoke('requestIgnoreBatteryOptimizations');

  static Future<void> openAutostartSettings() =>
      _invoke('openAutostartSettings');

  static Future<void> openAppDetails() => _invoke('openAppDetails');

  static Future<void> _invoke(String method) async {
    if (!isSupported) {
      return;
    }
    try {
      await _channel.invokeMethod<Object?>(method);
    } catch (error) {
      developer.log('$method failed', error: error);
    }
  }

  /// Offered on every start while notifications (or, for talents, the full
  /// screen call) are off, since then nothing reaches the phone. The rest
  /// is offered once.
  static Future<bool> shouldOfferSetup({required bool receivesCalls}) async {
    if (!isSupported) {
      return false;
    }
    final status = await check();
    if (status.criticalMissingFor(receivesCalls: receivesCalls)) {
      return true;
    }
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_shownKey) == true) {
      return false;
    }
    return status.missingFor(receivesCalls: receivesCalls) ||
        status.needsAutostart;
  }

  static Future<void> markOffered() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_shownKey, true);
  }
}
