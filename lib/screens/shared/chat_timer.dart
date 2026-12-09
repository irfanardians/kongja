import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/chat_room_clock.dart';
import '../../core/services/chat_service.dart';

/// The warning comes this long before the chat ends.
const Duration chatEndWarning = Duration(minutes: 10);

/// Rebuilds every second with the room's clock.
class _ChatClockBuilder extends StatefulWidget {
  const _ChatClockBuilder({required this.roomId, required this.builder});

  final String roomId;
  final Widget Function(
    BuildContext context,
    ChatRoomClock? clock,
    DateTime now,
  )
  builder;

  @override
  State<_ChatClockBuilder> createState() => _ChatClockBuilderState();
}

class _ChatClockBuilderState extends State<_ChatClockBuilder> {
  late final ValueNotifier<ChatRoomClock?> _clock = ChatService.roomClock(
    widget.roomId,
  );
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _clock.addListener(_changed);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clock.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _clock.value, DateTime.now());
}

/// The bar under the chat header with the time left. Shows a popup once when
/// [chatEndWarning] is left.
class ChatTimerBar extends StatefulWidget {
  const ChatTimerBar({super.key, required this.roomId, required this.isUser});

  final String roomId;
  final bool isUser;

  @override
  State<ChatTimerBar> createState() => _ChatTimerBarState();
}

class _ChatTimerBarState extends State<ChatTimerBar> {
  /// Rooms already warned in this app run, so reopening does not repeat it.
  static final Set<String> _warnedRooms = <String>{};

  void _maybeWarn(int? remaining) {
    if (remaining == null ||
        remaining <= 0 ||
        remaining > chatEndWarning.inSeconds ||
        !_warnedRooms.add(widget.roomId)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final minutes = (remaining / 60).ceil();
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(
            Icons.timer_outlined,
            color: Color(0xFFE08A00),
            size: 36,
          ),
          title: Text('Sisa waktu chat $minutes menit'),
          content: const Text(
            'Chat akan berakhir otomatis saat waktunya habis, di sisi kamu '
            'dan lawan bicara secara bersamaan.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Oke'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return _ChatClockBuilder(
      roomId: widget.roomId,
      builder: (context, clock, now) {
        if (clock == null) {
          return const SizedBox.shrink();
        }
        final remaining = clock.remainingSeconds(now);
        _maybeWarn(remaining);

        final (IconData icon, String text, Color color) = switch (clock) {
          _ when clock.isWaitingForTalent => (
            Icons.hourglass_top_rounded,
            widget.isUser
                ? 'Menunggu balasan talent. Waktu 1 jam mulai saat talent membalas.'
                : 'Balas untuk memulai chat. Waktu 1 jam mulai saat kamu membalas.',
            const Color(0xFF6B5E55),
          ),
          _ when clock.hasEnded(now) => (
            Icons.timer_off_outlined,
            'Waktu chat sudah habis',
            const Color(0xFFC43B3B),
          ),
          _ => (
            Icons.timer_outlined,
            'Sisa waktu ${ChatRoomClock.format(remaining ?? 0)}',
            (remaining ?? 0) <= chatEndWarning.inSeconds
                ? const Color(0xFFC43B3B)
                : const Color(0xFF2E7D4F),
          ),
        };

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: color.withValues(alpha: 0.10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Swaps the message box for a notice once the chat time is over, at the
/// same moment on both phones.
class ChatComposerGate extends StatelessWidget {
  const ChatComposerGate({
    super.key,
    required this.roomId,
    required this.child,
  });

  final String roomId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _ChatClockBuilder(
      roomId: roomId,
      builder: (context, clock, now) {
        if (clock == null || !clock.hasEnded(now)) {
          return child;
        }
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE9E4DE))),
          ),
          child: const Text(
            'Waktu chat sudah habis. Pesan tidak bisa dikirim lagi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF8B837D),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      },
    );
  }
}
