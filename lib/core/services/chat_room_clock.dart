import 'package:flutter/foundation.dart';

import 'session_extension.dart';

/// How long a chat room still runs, the same on the user's and the talent's
/// phone.
///
/// Phone clocks can be minutes apart, so the end is not taken from `ends_at`
/// and the phone's own clock. The server sends how many seconds are left;
/// each phone counts down from the moment it received that, so both reach
/// zero together (within the network delay).
@immutable
class ChatRoomClock {
  const ChatRoomClock({
    required this.status,
    required this.isActive,
    required this.endsAtLocal,
    this.isPaid = false,
    this.acceptByLocal,
    this.closedReason,
    this.extensionRequest,
    this.packagePrice,
    this.canFinish = false,
    this.canExtend = false,
    this.canAnswerExtension = false,
    this.isMeetChat = false,
  });

  /// Before the first reply from the talent: no time runs yet.
  static const ChatRoomClock waiting = ChatRoomClock(
    status: 'pending',
    isActive: false,
    endsAtLocal: null,
  );

  final String status;
  final bool isActive;

  /// When the chat ends, on this phone's clock. Null while not running.
  final DateTime? endsAtLocal;

  /// Ordered with coins (held until the session ends).
  final bool isPaid;

  /// Paid order: the talent must open the room before this, on this phone's
  /// clock, or the order is cancelled and refunded.
  final DateTime? acceptByLocal;

  /// Why a paid chat closed: finished, expired, not_answered or cancelled.
  final String? closedReason;

  /// The last request for one more hour.
  final SessionExtensionRequest? extensionRequest;

  /// Coins for one more hour of chat with this talent.
  final int? packagePrice;

  /// User: may tap "Selesai" (or cancel an order not opened yet).
  final bool canFinish;

  /// User: may ask for one more hour now.
  final bool canExtend;

  /// Talent: a request for one more hour waits for an answer.
  final bool canAnswerExtension;

  /// A meetup's own chat: free, closes 2 hours after the meetup starts.
  final bool isMeetChat;

  bool get isWaitingForTalent => status == 'pending';

  /// Closed for good: finished, time over, or an order nobody answered.
  bool get isClosed => status == 'completed' || status == 'cancelled';

  /// Seconds the talent still has to open a paid order at [now].
  int? acceptSecondsLeft(DateTime now) {
    final end = acceptByLocal;
    if (end == null) {
      return null;
    }
    final left = end.difference(now).inMilliseconds / 1000;
    return left <= 0 ? 0 : left.ceil();
  }

  /// Seconds left at [now]; null when the chat is not running.
  int? remainingSeconds(DateTime now) {
    final end = endsAtLocal;
    if (end == null) {
      return null;
    }
    final left = end.difference(now).inMilliseconds / 1000;
    return left <= 0 ? 0 : left.ceil();
  }

  bool hasEnded(DateTime now) {
    if (isClosed) {
      return true;
    }
    if (isWaitingForTalent) {
      return isPaid && (acceptSecondsLeft(now) ?? 1) <= 0;
    }
    if (!isActive) {
      return true;
    }
    return (remainingSeconds(now) ?? 1) <= 0;
  }

  /// Reads the `room` object of a chat room from the server.
  /// [receivedAt] is when this phone got the response.
  static ChatRoomClock? fromRoom(Object? room, {required DateTime receivedAt}) {
    if (room is! Map) {
      return null;
    }
    final status = room['status']?.toString().trim().toLowerCase() ?? '';
    final isActive = room['is_active_now'] == true;

    DateTime? endsAt;
    final remaining = room['chat_remaining_seconds'];
    if (remaining is num) {
      endsAt = receivedAt.add(
        Duration(milliseconds: (remaining * 1000).round()),
      );
    } else {
      // Older server: correct ends_at by how far the clocks are apart.
      final serverEndsAt = DateTime.tryParse(room['ends_at']?.toString() ?? '');
      final serverNow = DateTime.tryParse(
        room['server_time']?.toString() ?? '',
      );
      if (serverEndsAt != null) {
        final skew = serverNow == null
            ? Duration.zero
            : receivedAt.difference(serverNow);
        endsAt = serverEndsAt.add(skew).toLocal();
      }
    }

    final order = room['chat_order'];
    final acceptRemaining = order is Map
        ? order['accept_remaining_seconds']
        : null;
    final billing = room['billing'];
    final price = billing is Map ? billing['package_coin_amount'] : null;
    final permissions = room['permissions'] is Map
        ? room['permissions'] as Map
        : const {};

    return ChatRoomClock(
      status: status,
      isActive: isActive,
      endsAtLocal: isActive ? endsAt : null,
      isPaid: order is Map,
      acceptByLocal: acceptRemaining is num
          ? receivedAt.add(Duration(seconds: acceptRemaining.toInt()))
          : null,
      closedReason: order is Map ? order['closed_reason']?.toString() : null,
      extensionRequest: SessionExtensionRequest.fromJson(
        room['extension_request'],
        receivedAt: receivedAt,
      ),
      packagePrice: price is num ? price.toInt() : null,
      canFinish: permissions['can_finish_chat'] == true,
      canExtend: permissions['can_extend'] == true,
      canAnswerExtension: permissions['can_answer_extension'] == true,
      isMeetChat: (room['meet_booking_id']?.toString() ?? '').isNotEmpty,
    );
  }

  /// Keeps the countdown steady: a new reading only moves the end when it
  /// differs by more than the network can explain.
  ChatRoomClock settle(ChatRoomClock? previous) {
    final oldEnd = previous?.endsAtLocal;
    final newEnd = endsAtLocal;
    if (oldEnd == null ||
        newEnd == null ||
        previous!.status != status ||
        previous.isActive != isActive) {
      return this;
    }
    if (newEnd.difference(oldEnd).abs() <= const Duration(seconds: 2)) {
      // Same end: keep the steady countdown, take everything else new.
      return ChatRoomClock(
        status: status,
        isActive: isActive,
        endsAtLocal: oldEnd,
        isPaid: isPaid,
        acceptByLocal: acceptByLocal,
        closedReason: closedReason,
        extensionRequest: extensionRequest,
        packagePrice: packagePrice,
        canFinish: canFinish,
        canExtend: canExtend,
        canAnswerExtension: canAnswerExtension,
        isMeetChat: isMeetChat,
      );
    }
    return this;
  }

  /// "00:45:12"
  static String format(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(safe ~/ 3600)}:${two(safe % 3600 ~/ 60)}:${two(safe % 60)}';
  }
}
