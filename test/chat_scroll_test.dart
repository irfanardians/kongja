import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/shared/chat_scroll.dart';

class _Chat extends StatefulWidget {
  const _Chat({super.key});

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> with ChatScrollFollow<_Chat> {
  final ScrollController _controller = ScrollController();
  int count = 60;

  @override
  ScrollController get chatScrollController => _controller;

  @override
  void initState() {
    super.initState();
    initChatScroll();
  }

  @override
  void dispose() {
    disposeChatScroll();
    _controller.dispose();
    super.dispose();
  }

  void receive() {
    setState(() => count += 1);
    followLatest(newIncoming: 1);
  }

  void send() {
    setState(() => count += 1);
    scrollToLatest();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ListView.builder(
            controller: _controller,
            itemCount: count,
            itemBuilder: (_, index) =>
                SizedBox(height: 50, child: Text('message $index')),
          ),
        ),
        Positioned(right: 16, bottom: 12, child: jumpToLatestButton()),
      ],
    );
  }
}

void main() {
  Future<_ChatState> open(WidgetTester tester) async {
    final key = GlobalKey<_ChatState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: _Chat(key: key)),
      ),
    );
    key.currentState!.followLatest();
    await tester.pumpAndSettle();
    return key.currentState!;
  }

  double distanceFromBottom(_ChatState chat) {
    final position = chat.chatScrollController.position;
    return position.maxScrollExtent - position.pixels;
  }

  testWidgets('opens at the latest message and follows while there', (
    tester,
  ) async {
    final chat = await open(tester);
    expect(distanceFromBottom(chat), 0);

    chat.receive();
    await tester.pumpAndSettle();
    expect(distanceFromBottom(chat), 0);
  });

  testWidgets('reading older messages is not interrupted by new ones', (
    tester,
  ) async {
    final chat = await open(tester);
    // The user scrolls up by hand to read older messages.
    await tester.fling(find.byType(ListView), const Offset(0, 1500), 3000);
    await tester.pumpAndSettle();
    final reading = chat.chatScrollController.position.pixels;
    expect(distanceFromBottom(chat), greaterThan(300));

    chat.receive();
    chat.receive();
    await tester.pumpAndSettle();
    expect(chat.chatScrollController.position.pixels, reading);
    // The button shows the two new messages and jumps down.
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-jump-to-latest')));
    await tester.pumpAndSettle();
    expect(distanceFromBottom(chat), 0);
    expect(find.text('2'), findsNothing);
  });

  testWidgets('sending always goes down to the latest message', (tester) async {
    final chat = await open(tester);
    await tester.fling(find.byType(ListView), const Offset(0, 1500), 3000);
    await tester.pumpAndSettle();

    chat.send();
    await tester.pumpAndSettle();
    expect(distanceFromBottom(chat), 0);
  });
}
