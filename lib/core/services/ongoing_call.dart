import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The "call in progress" foreground service (OngoingCallService.kt): keeps
/// microphone and camera working while the call screen is out of sight.
class OngoingCall {
  OngoingCall._();

  static const MethodChannel _channel = MethodChannel('kongja/system');

  /// The call it runs for, so a repeated start is not sent again.
  static String? _roomId;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts once the call is connected, while the app is on screen.
  static Future<void> start({
    required String roomId,
    required bool isVideo,
    required String peerName,
  }) async {
    if (!_isAndroid || _roomId == roomId) {
      return;
    }
    _roomId = roomId;
    try {
      await _channel.invokeMethod<bool>('startOngoingCall', {
        'is_video': isVideo,
        'peer_name': peerName,
      });
    } catch (error) {
      developer.log('Ongoing call service not started', error: error);
    }
  }

  /// Stops it when [roomId]'s call is over (or any, without one).
  static Future<void> stop([String? roomId]) async {
    if (!_isAndroid ||
        _roomId == null ||
        (roomId != null && roomId != _roomId)) {
      return;
    }
    _roomId = null;
    try {
      await _channel.invokeMethod<bool>('stopOngoingCall');
    } catch (_) {}
  }
}
