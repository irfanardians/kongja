import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/auth/auth_session.dart';
import '../../core/services/auth_service.dart';
import '../../core/l10n/app_language.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/session_extension.dart';
import '../../main.dart';
import 'session_billing.dart';

/// Asks the talent to accept or reject one more hour, wherever the talent is
/// in the app.
///
/// The room screens (chat, call, video) also ask when the request shows up
/// in their session. Every place goes through [markAsked], so a request is
/// asked about once, by whichever sees it first.
class ExtensionPrompt {
  ExtensionPrompt._();

  static final Set<String> _asked = <String>{};
  static StreamSubscription<Map<String, dynamic>>? _subscription;

  /// True the first time [roomId] and request [key] are seen.
  static bool markAsked(String roomId, String key) {
    if (key.isEmpty) {
      return true;
    }
    return _asked.add('$roomId:$key');
  }

  /// The request key of a request made at [requestedAt], as the room
  /// screens compute it.
  static String keyFor(Object? requestedAt) =>
      DateTime.tryParse(requestedAt?.toString() ?? '')?.toIso8601String() ?? '';

  /// Call once at start-up.
  static void initialize() {
    _subscription ??= ChatService.realtime.notificationActivityStream.listen(
      _onActivity,
    );
  }

  static void _onActivity(Map<String, dynamic> activity) {
    if (activity['type'] != 'session_extension_requested') {
      return;
    }
    if (AuthSession.instance.role?.trim().toLowerCase() != 'talent') {
      return;
    }
    final roomId = activity['room_id']?.toString().trim() ?? '';
    final coins = activity['coin_amount'];
    if (roomId.isEmpty ||
        coins is! num ||
        !markAsked(roomId, keyFor(activity['created_at']))) {
      return;
    }
    unawaited(
      _ask(
        roomId: roomId,
        coins: coins.toInt(),
        isChat: activity['channel_type']?.toString() == 'chat',
      ),
    );
  }

  static Future<void> _ask({
    required String roomId,
    required int coins,
    required bool isChat,
  }) async {
    final context = MyApp.navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) {
      return;
    }
    final accept = await askAcceptExtension(context, minutes: 60, coins: coins);
    if (accept == null || !context.mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (accept) {
        await SessionExtensionService.accept(roomId);
      } else {
        await SessionExtensionService.reject(roomId);
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            accept
                ? tr('One more hour was added.', 'Waktu ditambah 1 jam.')
                : tr('The request was declined.', 'Permintaan ditolak.'),
          ),
        ),
      );
    } on NotEnoughCoinsException {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The user no longer has enough coins. No time was added.',
              'Koin pengguna tidak cukup lagi. Waktu tidak ditambah.',
            ),
          ),
        ),
      );
    } on Exception catch (error) {
      messenger?.showSnackBar(SnackBar(content: Text(error.toString())));
    }
    if (isChat) {
      await ChatService.refreshRoom(roomId);
    }
  }
}
