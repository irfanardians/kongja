import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../core/services/chat_room_clock.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/session_extension.dart';
import '../../core/l10n/app_language.dart';
import 'extension_prompt.dart';
import 'session_billing.dart';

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

String _hourMinute(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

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

  bool _busy = false;

  /// User: asks the talent for one more hour.
  Future<void> _requestExtension(int price) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await SessionExtensionService.request(
        widget.roomId,
        expectedCoinAmount: price,
      );
      await ChatService.refreshRoom(widget.roomId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Asked the talent for one more hour. Coins are held only if accepted.',
                'Talent diminta menambah 1 jam. Koin baru ditahan kalau disetujui.',
              ),
            ),
          ),
        );
      }
    } on NotEnoughCoinsException {
      if (mounted) {
        await showNotEnoughCoinsDialog(context);
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// Talent: asks once per request whether to add one more hour.
  void _maybeAskTalent(ChatRoomClock clock) {
    final request = clock.extensionRequest;
    if (widget.isUser ||
        !clock.canAnswerExtension ||
        request == null ||
        !request.isPending ||
        !ExtensionPrompt.markAsked(widget.roomId, request.key)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      final accept = await askAcceptExtension(
        context,
        minutes: 60,
        coins: request.coinAmount,
      );
      if (accept == null || !mounted) {
        return;
      }
      await _answerExtension(accept);
    });
  }

  /// Talent: accepts or rejects the pending request, from the popup or
  /// from the buttons in the bar.
  Future<void> _answerExtension(bool accept) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (accept) {
        await SessionExtensionService.accept(widget.roomId);
      } else {
        await SessionExtensionService.reject(widget.roomId);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            accept
                ? tr('One more hour was added.', 'Waktu ditambah 1 jam.')
                : tr('The request was declined.', 'Permintaan ditolak.'),
          ),
        ),
      );
    } on NotEnoughCoinsException {
      messenger.showSnackBar(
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
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      await ChatService.refreshRoom(widget.roomId);
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _maybeWarn(int? remaining, ChatRoomClock clock) {
    if (remaining == null ||
        remaining <= 0 ||
        remaining > chatEndWarning.inSeconds ||
        !_warnedRooms.add(widget.roomId)) {
      return;
    }
    final price = clock.packagePrice;
    final canAsk = widget.isUser && clock.canExtend && price != null;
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
          title: Text(
            tr(
              '$minutes minutes of chat left',
              'Sisa waktu obrolan $minutes menit',
            ),
          ),
          content: Text(
            canAsk
                ? tr(
                    'The chat ends automatically when time runs out. Want one more hour for $price coins? The talent has to accept first.',
                    'Obrolan berakhir otomatis saat waktunya habis. Mau tambah '
                        '1 jam seharga $price koin? Talent harus menyetujui dulu.',
                  )
                : tr(
                    'The chat ends automatically when time runs out, for you and the other person at the same time.',
                    'Obrolan akan berakhir otomatis saat waktunya habis, di sisi kamu '
                        'dan lawan bicara secara bersamaan.',
                  ),
          ),
          actions: [
            if (canAsk)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(tr('Later', 'Nanti')),
              ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                if (canAsk) {
                  unawaited(_requestExtension(price));
                }
              },
              child: Text(
                canAsk ? tr('Add 1 hour', 'Tambah 1 jam') : tr('OK', 'Oke'),
              ),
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
        _maybeWarn(remaining, clock);
        _maybeAskTalent(clock);
        final request = clock.extensionRequest;
        final price = clock.packagePrice;

        final closesAt = clock.endsAtLocal;
        final (IconData icon, String text, Color color) = switch (clock) {
          _ when clock.isMeetChat && (clock.isClosed || clock.hasEnded(now)) => (
            Icons.timer_off_outlined,
            tr(
              'The meetup chat has closed (2 hours after the start). Messages stay readable.',
              'Chat meetup sudah ditutup (2 jam setelah jam mulai). Pesan tetap bisa dibaca.',
            ),
            const Color(0xFF8B837D),
          ),
          _ when clock.isMeetChat => (
            Icons.place_outlined,
            closesAt == null
                ? tr('Meetup chat', 'Chat meetup')
                : tr(
                    'Meetup chat · free · closes at ${_hourMinute(closesAt)}',
                    'Chat meetup · gratis · tutup pukul ${_hourMinute(closesAt)}',
                  ),
            const Color(0xFF2F7D5B),
          ),
          _ when clock.isClosed => (
            Icons.timer_off_outlined,
            chatClosedText(clock, isUser: widget.isUser),
            const Color(0xFF8B837D),
          ),
          _ when clock.isWaitingForTalent && clock.isPaid => (
            Icons.hourglass_top_rounded,
            widget.isUser
                ? tr(
                    'Waiting for the talent to open the chat · ${ChatRoomClock.format(clock.acceptSecondsLeft(now) ?? 0)}. If not, your coins come back.',
                    'Menunggu talent masuk · ${ChatRoomClock.format(clock.acceptSecondsLeft(now) ?? 0)}. '
                        'Kalau tidak masuk, koin kamu kembali.',
                  )
                : tr(
                    'Opening this chat starts the 1 hour.',
                    'Membuka obrolan ini memulai waktu 1 jam.',
                  ),
            const Color(0xFF6B5E55),
          ),
          _ when clock.isWaitingForTalent => (
            Icons.hourglass_top_rounded,
            widget.isUser
                ? tr(
                    'Waiting for the talent\'s reply. The 1 hour starts when the talent replies.',
                    'Menunggu balasan talent. Waktu 1 jam mulai saat talent membalas.',
                  )
                : tr(
                    'Reply to start the chat. The 1 hour starts when you reply.',
                    'Balas untuk memulai obrolan. Waktu 1 jam mulai saat kamu membalas.',
                  ),
            const Color(0xFF6B5E55),
          ),
          _ when clock.hasEnded(now) => (
            Icons.timer_off_outlined,
            tr('Chat time is over', 'Waktu obrolan sudah habis'),
            const Color(0xFFC43B3B),
          ),
          _ when request != null && request.isPending => (
            Icons.more_time_rounded,
            widget.isUser
                ? tr(
                    '${ChatRoomClock.format(remaining ?? 0)} left · waiting for the talent to accept 1 more hour',
                    'Sisa ${ChatRoomClock.format(remaining ?? 0)} · menunggu talent menyetujui tambahan 1 jam',
                  )
                : tr(
                    '${ChatRoomClock.format(remaining ?? 0)} left · the user asks for 1 more hour',
                    'Sisa ${ChatRoomClock.format(remaining ?? 0)} · pengguna meminta tambahan 1 jam',
                  ),
            const Color(0xFFB7791F),
          ),
          _ => (
            Icons.timer_outlined,
            tr(
              '${ChatRoomClock.format(remaining ?? 0)} left',
              'Sisa waktu ${ChatRoomClock.format(remaining ?? 0)}',
            ),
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
              if (widget.isUser &&
                  clock.canExtend &&
                  price != null &&
                  !clock.hasEnded(now))
                TextButton(
                  onPressed: _busy ? null : () => _requestExtension(price),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(tr('+1 hour', '+1 jam')),
                ),
              // Talent: answer here too, in case the popup was missed.
              if (!widget.isUser &&
                  clock.canAnswerExtension &&
                  request != null &&
                  request.isPending &&
                  !clock.hasEnded(now)) ...[
                TextButton(
                  key: const Key('chat-extension-reject'),
                  onPressed: _busy ? null : () => _answerExtension(false),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFC43B3B),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(tr('Reject', 'Tolak')),
                ),
                FilledButton(
                  key: const Key('chat-extension-accept'),
                  onPressed: _busy ? null : () => _answerExtension(true),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(tr('Accept', 'Terima')),
                ),
              ],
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
    this.isUser = false,
    this.onReorder,
  });

  final String roomId;
  final Widget child;
  final bool isUser;

  /// User: start a new paid chat with the same talent.
  final VoidCallback? onReorder;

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                clock.isClosed
                    ? chatClosedText(clock, isUser: isUser)
                    : tr(
                        'Chat time is over. Messages can no longer be sent.',
                        'Waktu obrolan sudah habis. Pesan tidak bisa dikirim lagi.',
                      ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF8B837D),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isUser && onReorder != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onReorder,
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    label: Text(tr('Start a new chat', 'Mulai sesi baru')),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// What a closed paid chat says: who ended it and where the coins went.
String chatClosedText(ChatRoomClock clock, {required bool isUser}) {
  switch (clock.closedReason) {
    case 'finished':
      return isUser
          ? tr(
              'You ended this chat. The coins went to the talent.',
              'Kamu mengakhiri obrolan ini. Koin sudah diteruskan ke talent.',
            )
          : tr(
              'The user ended this chat. The coins are in your earnings.',
              'Pengguna mengakhiri obrolan ini. Koin sudah masuk ke pendapatanmu.',
            );
    case 'not_answered':
      return isUser
          ? tr(
              'The talent did not open the chat within 10 minutes. Your coins came back.',
              'Talent tidak masuk dalam 10 menit. Koin kamu sudah dikembalikan.',
            )
          : tr(
              'This order was cancelled: it was not opened within 10 minutes.',
              'Pesanan ini batal karena tidak dibuka dalam 10 menit.',
            );
    case 'cancelled':
      return isUser
          ? tr(
              'You cancelled this order. Your coins came back.',
              'Kamu membatalkan pesanan ini. Koin kamu sudah dikembalikan.',
            )
          : tr(
              'The user cancelled this order.',
              'Pengguna membatalkan pesanan ini.',
            );
    default:
      return tr(
        'Chat time is over. Messages can no longer be sent.',
        'Waktu obrolan sudah habis. Pesan tidak bisa dikirim lagi.',
      );
  }
}
