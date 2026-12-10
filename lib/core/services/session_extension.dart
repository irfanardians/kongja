import 'dart:convert';

import 'api_client.dart';
import 'auth_service.dart';
import '../l10n/app_language.dart';

/// The user's request for one more hour in a telephone, video or chat
/// session. The talent accepts (the coins are held then) or rejects it.
class SessionExtensionRequest {
  const SessionExtensionRequest({
    required this.status,
    required this.coinAmount,
    required this.requestedAt,
    required this.answerBy,
  });

  /// pending, accepted, rejected, failed (coins ran out) or expired.
  final String status;
  final int coinAmount;
  final DateTime? requestedAt;

  /// Until when the talent can answer, on this phone's clock.
  final DateTime? answerBy;

  bool get isPending => status == 'pending';

  /// A key that changes with every new request, to answer each one once.
  String get key => requestedAt?.toIso8601String() ?? '';

  /// Seconds the talent still has to answer at [now].
  int secondsLeft(DateTime now) {
    final end = answerBy;
    if (end == null) {
      return 0;
    }
    final left = end.difference(now).inSeconds;
    return left < 0 ? 0 : left;
  }

  /// Reads `extension_request` of a session from the server.
  static SessionExtensionRequest? fromJson(
    Object? json, {
    DateTime? receivedAt,
  }) {
    if (json is! Map) {
      return null;
    }
    final remaining = json['remaining_seconds'];
    final now = receivedAt ?? DateTime.now();
    return SessionExtensionRequest(
      status: json['status']?.toString() ?? '',
      coinAmount: (json['coin_amount'] as num?)?.toInt() ?? 0,
      requestedAt: DateTime.tryParse(json['requested_at']?.toString() ?? ''),
      answerBy: remaining is num
          ? now.add(Duration(seconds: remaining.toInt()))
          : null,
    );
  }
}

/// Requests for one more hour: the user asks, the talent answers.
class SessionExtensionService {
  SessionExtensionService._();

  /// User: ask the talent for one more hour at [expectedCoinAmount].
  static Future<void> request(
    String roomId, {
    required int expectedCoinAmount,
  }) => _post(
    '/sessions/$roomId/extend',
    body: {'expected_coin_amount': expectedCoinAmount},
    fallback: tr('Failed to ask for more time', 'Gagal meminta tambahan waktu'),
  );

  /// Talent: accept. The user's coins are held and the hour is added.
  static Future<void> accept(String roomId) => _post(
    '/sessions/$roomId/extend/accept',
    fallback: tr('Failed to accept', 'Gagal menerima'),
  );

  /// Talent: reject. Nothing is held; the session ends as planned.
  static Future<void> reject(String roomId) => _post(
    '/sessions/$roomId/extend/reject',
    fallback: tr('Failed to reject', 'Gagal menolak'),
  );

  static Future<void> _post(
    String path, {
    Map<String, dynamic>? body,
    required String fallback,
  }) async {
    final response = await ApiClient.postJson(
      path,
      body: body ?? const {},
      authorized: true,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    throwIfNotEnoughCoins(response.body);
    String message = fallback;
    try {
      final decoded = jsonDecode(response.body);
      final raw = decoded is Map ? decoded['message'] : null;
      if (raw is String && raw.trim().isNotEmpty) {
        message = raw.trim();
      } else if (raw is List && raw.isNotEmpty) {
        message = raw.join('\n');
      }
    } on FormatException {
      // Keep the fallback.
    }
    throw AuthServiceException(message);
  }
}
