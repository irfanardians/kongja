import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Scrolling of a chat like WhatsApp:
/// - opening the chat starts at the latest message;
/// - your own message always scrolls down to it;
/// - new data only follows when you are already at the bottom, so reading
///   older messages is never interrupted;
/// - away from the bottom, a button jumps back and counts new messages.
mixin ChatScrollFollow<T extends StatefulWidget> on State<T> {
  ScrollController get chatScrollController;

  /// Counted as "at the latest message" within this distance.
  static const double _nearLatest = 120;

  /// The jump button shows from this far up.
  static const double _buttonFrom = 300;

  final ValueNotifier<bool> _awayFromLatest = ValueNotifier<bool>(false);
  final ValueNotifier<int> _unseen = ValueNotifier<int>(0);
  bool _placed = false;

  /// Until the user scrolls by hand, the chat sticks to the latest message
  /// (pictures still loading make the list grow after opening).
  bool _userScrolled = false;

  void initChatScroll() => chatScrollController.addListener(_onScroll);

  void disposeChatScroll() {
    chatScrollController.removeListener(_onScroll);
    _awayFromLatest.dispose();
    _unseen.dispose();
  }

  double get _distanceFromLatest {
    final position = chatScrollController.position;
    return position.maxScrollExtent - position.pixels;
  }

  void _onScroll() {
    if (!chatScrollController.hasClients) {
      return;
    }
    if (chatScrollController.position.userScrollDirection !=
        ScrollDirection.idle) {
      _userScrolled = true;
    }
    final distance = _distanceFromLatest;
    _awayFromLatest.value = distance > _buttonFrom;
    if (distance <= _nearLatest) {
      _unseen.value = 0;
    }
  }

  /// The chat moved to an older message on purpose (e.g. tapping a quoted
  /// reply): new data must not pull it back down.
  void markReadingOlder() => _userScrolled = true;

  /// After sending: always down to the latest message.
  void scrollToLatest() => _scrollDown();

  /// After new data arrived: follows only when already at the bottom.
  /// [newIncoming] messages from the other side are counted on the button.
  void followLatest({int newIncoming = 0}) {
    if (!_placed || !chatScrollController.hasClients || !_userScrolled) {
      // Just opened: start at, and stay on, the latest message.
      _scrollDown(jump: true);
      return;
    }
    if (_distanceFromLatest <= _nearLatest) {
      _scrollDown();
      return;
    }
    if (newIncoming > 0) {
      _unseen.value += newIncoming;
    }
  }

  void _scrollDown({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !chatScrollController.hasClients) {
        return;
      }
      _unseen.value = 0;
      if (!jump) {
        await chatScrollController.animateTo(
          chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      // A long list only knows its full length near the end: settle there.
      for (var i = 0; i < 4; i++) {
        if (!mounted || !chatScrollController.hasClients) {
          return;
        }
        final end = chatScrollController.position.maxScrollExtent;
        if (end - chatScrollController.position.pixels < 1) {
          break;
        }
        chatScrollController.jumpTo(end);
        await WidgetsBinding.instance.endOfFrame;
      }
      _placed = true;
    });
  }

  /// The round "down" button, with the number of new messages.
  Widget jumpToLatestButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: _awayFromLatest,
      builder: (context, away, _) => ValueListenableBuilder<int>(
        valueListenable: _unseen,
        builder: (context, unseen, _) {
          final visible = away || unseen > 0;
          return AnimatedScale(
            scale: visible ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  key: const ValueKey('chat-jump-to-latest'),
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 3,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: visible ? _scrollDown : null,
                    child: const Padding(
                      padding: EdgeInsets.all(9),
                      child: Icon(
                        Icons.keyboard_double_arrow_down_rounded,
                        color: Color(0xFF6B5E55),
                        size: 24,
                      ),
                    ),
                  ),
                ),
                if (unseen > 0)
                  Positioned(
                    top: -6,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      constraints: const BoxConstraints(minWidth: 20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF25A35A),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        unseen > 99 ? '99+' : '$unseen',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
