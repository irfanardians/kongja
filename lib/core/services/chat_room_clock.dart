import 'package:flutter/foundation.dart';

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

  bool get isWaitingForTalent => status == 'pending';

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
    if (isWaitingForTalent) {
      return false;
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

    return ChatRoomClock(
      status: status,
      isActive: isActive,
      endsAtLocal: isActive ? endsAt : null,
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
      return previous;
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
