import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/chat_service.dart';

/// Where a message I sent is, shown as ticks like WhatsApp.
enum ChatOutgoingState {
  /// On its way to the server (clock).
  pending,

  /// On the server, not yet on the other phone (one grey tick).
  sent,

  /// On the other phone (two grey ticks).
  delivered,

  /// Read by the other side (two blue ticks).
  read,

  /// Not sent: tap to resend.
  failed,
}

/// The state of a sent message from the room's ticks.
ChatOutgoingState outgoingStateFrom(ChatTicks ticks, ChatMessageData message) {
  if (ticks.isRead(message)) {
    return ChatOutgoingState.read;
  }
  if (ticks.isDelivered(message)) {
    return ChatOutgoingState.delivered;
  }
  return ChatOutgoingState.sent;
}

class ChatTickIcon extends StatelessWidget {
  const ChatTickIcon({super.key, required this.state, this.onDark = true});

  final ChatOutgoingState state;

  /// On a dark bubble the grey ticks are light.
  final bool onDark;

  static const Color _blue = Color(0xFF53BDEB);

  @override
  Widget build(BuildContext context) {
    final grey = onDark ? Colors.white70 : const Color(0xFF8B837D);
    return switch (state) {
      ChatOutgoingState.pending => Icon(
        Icons.schedule_rounded,
        size: 13,
        color: grey,
        semanticLabel: tr('Sending', 'Mengirim'),
      ),
      ChatOutgoingState.sent => Icon(
        Icons.done_rounded,
        size: 16,
        color: grey,
        semanticLabel: tr('Sent', 'Terkirim'),
      ),
      ChatOutgoingState.delivered => Icon(
        Icons.done_all_rounded,
        size: 16,
        color: grey,
        semanticLabel: tr('Delivered', 'Diterima'),
      ),
      ChatOutgoingState.read => Icon(
        Icons.done_all_rounded,
        size: 16,
        color: _blue,
        semanticLabel: tr('Read', 'Dibaca'),
      ),
      ChatOutgoingState.failed => const Icon(
        Icons.error_outline_rounded,
        size: 14,
        color: Color(0xFFFFB4B4),
      ),
    };
  }
}

/// Whose message a quote shows: "Anda" for mine, else the other's name.
String replyAuthorName(
  ChatReplyPreview reply, {
  required String myAccountId,
  required String myRole,
  required String counterpartName,
}) {
  final mine = reply.senderAccountId.isNotEmpty
      ? reply.senderAccountId == myAccountId
      : reply.senderRole == myRole;
  return mine ? tr('You', 'Anda') : counterpartName;
}

String _replyText(ChatReplyPreview reply) {
  if (reply.text.trim().isNotEmpty) {
    return reply.text.trim();
  }
  return switch (reply.messageType) {
    'image' => tr('📷 Photo', '📷 Foto'),
    'voice' => tr('🎤 Voice note', '🎤 Pesan suara'),
    _ => tr('Message not available', 'Pesan tidak tersedia'),
  };
}

const Color _quoteAccentMine = Color(0xFFF3C892);
const Color _quoteAccentTheirs = Color(0xFFCA6C34);

/// The quoted message inside a reply bubble; tap to jump to the original.
class ChatReplyQuote extends StatelessWidget {
  const ChatReplyQuote({
    super.key,
    required this.reply,
    required this.authorName,
    required this.onDark,
    this.onTap,
  });

  final ChatReplyPreview reply;
  final String authorName;

  /// Inside my dark bubble.
  final bool onDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = onDark ? _quoteAccentMine : _quoteAccentTheirs;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: onDark
              ? Colors.white.withValues(alpha: 0.10)
              : const Color(0xFFF6EFE7),
          borderRadius: BorderRadius.circular(10),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(10),
                  ),
                ),
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _replyText(reply),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onDark
                              ? Colors.white70
                              : const Color(0xFF6B5E55),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Above the text field while replying: who and what, with a close button.
class ChatReplyComposerBar extends StatelessWidget {
  const ChatReplyComposerBar({
    super.key,
    required this.reply,
    required this.authorName,
    required this.onClose,
  });

  final ChatReplyPreview reply;
  final String authorName;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6EFE7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: const BoxDecoration(
                color: _quoteAccentTheirs,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(14),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Replying to $authorName', 'Membalas $authorName'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _quoteAccentTheirs,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _replyText(reply),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF6B5E55),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Cancel reply', 'Batal membalas'),
              icon: const Icon(Icons.close_rounded, size: 20),
              color: const Color(0xFF6B5E55),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// Swipe a bubble to the right to reply, like WhatsApp. The bubble follows
/// the finger a little and a reply icon appears behind it.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const double _trigger = 64;
  static const double _max = 84;

  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(() => setState(() => _offset = _back.value));
  double _offset = 0;
  bool _fired = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails details) {
    final next = (_offset + details.delta.dx).clamp(0.0, _max);
    if (!_fired && next >= _trigger) {
      _fired = true;
      HapticFeedback.lightImpact();
    }
    setState(() => _offset = next);
  }

  void _end(DragEndDetails _) {
    if (_fired) {
      widget.onReply();
    }
    _fired = false;
    _back.value = _offset;
    _back.animateTo(0, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    final progress = (_offset / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 4,
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.6 + 0.4 * progress,
                child: const CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(0x1A000000),
                  child: Icon(
                    Icons.reply_rounded,
                    size: 18,
                    color: Color(0xFF4C4844),
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(offset: Offset(_offset, 0), child: widget.child),
        ],
      ),
    );
  }
}

enum ChatMessageAction { reply, copy }

/// Long press on a bubble: reply, or copy its text.
Future<void> showChatMessageActions(
  BuildContext context, {
  required ChatMessageData message,
  required VoidCallback onReply,
}) async {
  HapticFeedback.mediumImpact();
  final hasText =
      message.messageType == 'text' && message.text.trim().isNotEmpty;
  final action = await showModalBottomSheet<ChatMessageAction>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFE0D8CF),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: Text(tr('Reply', 'Balas')),
              onTap: () => Navigator.pop(context, ChatMessageAction.reply),
            ),
            if (hasText)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(tr('Copy', 'Salin')),
                onTap: () => Navigator.pop(context, ChatMessageAction.copy),
              ),
          ],
        ),
      ),
    ),
  );
  switch (action) {
    case ChatMessageAction.reply:
      onReply();
    case ChatMessageAction.copy:
      await Clipboard.setData(ClipboardData(text: message.text));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Message copied', 'Pesan disalin'))),
        );
      }
    case null:
      break;
  }
}
