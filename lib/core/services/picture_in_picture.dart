import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android picture-in-picture for video calls (see MainActivity.kt): while
/// enabled, leaving the app shrinks it to a small floating window.
class PictureInPicture {
  PictureInPicture._();

  static const MethodChannel _channel = MethodChannel('kongja/pip');

  /// True while the app is shown as the small floating window.
  static final ValueNotifier<bool> isActive = ValueNotifier<bool>(false);

  static bool _enabled = false;
  static bool _listening = false;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Turns the shrink-on-leave on during a call and off after it. Cheap to
  /// call repeatedly.
  static Future<void> setEnabled(bool enabled) async {
    if (!_isAndroid || enabled == _enabled) {
      return;
    }
    _enabled = enabled;
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') {
          isActive.value = call.arguments == true;
        }
      });
    }
    try {
      await _channel.invokeMethod<bool>('setEnabled', {'enabled': enabled});
    } catch (error) {
      developer.log('Picture-in-picture not available', error: error);
    }
    if (!enabled) {
      isActive.value = false;
    }
  }
}
