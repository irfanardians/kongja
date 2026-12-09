import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One push that reached this phone, as the Android code noted it.
@immutable
class PushLogEntry {
  const PushLogEntry({
    required this.at,
    required this.type,
    required this.outcome,
    required this.appVisible,
  });

  final DateTime at;
  final String type;
  final String outcome;
  final bool appVisible;

  /// Reads the JSON list the Android code keeps, newest first.
  static List<PushLogEntry> listFromJson(String? text) {
    if (text == null || text.trim().isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is! List) {
        return const [];
      }
      return [
        for (final row in decoded)
          if (row is Map)
            PushLogEntry(
              at: DateTime.fromMillisecondsSinceEpoch(
                (row['at'] as num?)?.toInt() ?? 0,
              ),
              type: row['type']?.toString() ?? '',
              outcome: row['outcome']?.toString() ?? '',
              appVisible: row['app_visible'] == true,
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// "Panggilan suara", "Pesan chat", … for the list.
  String get label => switch (type) {
    'telephone_ringing' => 'Panggilan suara',
    'video_ringing' => 'Video call',
    'incoming_call_cancelled' => 'Panggilan berakhir',
    'chat_message_created' ||
    'chat_room_activated' ||
    'chat_room_created' ||
    'chat_room_reactivated' => 'Pesan chat',
    _ when type.startsWith('meet_') => 'Booking / meeting',
    _ => type,
  };
}

/// Shows, without a cable to a computer, whether pushes reach this phone.
class PushDiagnostics {
  PushDiagnostics._();

  static const MethodChannel _channel = MethodChannel('kongja/incoming_call');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<List<PushLogEntry>> readLog() async {
    if (!isSupported) {
      return const [];
    }
    try {
      return PushLogEntry.listFromJson(
        await _channel.invokeMethod<String>('pushLog'),
      );
    } catch (_) {
      return const [];
    }
  }

  /// This phone's FCM token, for a test message from the Firebase Console.
  static Future<String?> token() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }
}
