import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/screens/shared/slide_to_answer.dart';

Future<int Function()> _pump(WidgetTester tester) async {
  var answers = 0;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: SlideToAnswer(onAnswer: () => answers++)),
      ),
    ),
  );
  return () => answers;
}

ChatSessionSummary _chat({required String status, required bool active}) =>
    ChatSessionSummary(
      roomId: 'r1',
      counterpartName: 'A',
      counterpartAvatarUrl: '',
      counterpartAccountId: 'a',
      counterpartCountry: '',
      counterpartCountryCode: '',
      counterpartRole: 'user',
      channelType: 'chat',
      lastMessageText: '',
      lastMessageTimeLabel: '',
      isActiveNow: active,
      status: status,
      unreadCount: 0,
    );

void main() {
  testWidgets('sliding the phone all the way up answers', (tester) async {
    final answers = await _pump(tester);
    await tester.drag(find.byIcon(Icons.call_rounded), const Offset(0, -150));
    await tester.pump();
    expect(answers(), 1);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a short slide or a tap does not answer', (tester) async {
    final answers = await _pump(tester);
    await tester.drag(find.byIcon(Icons.call_rounded), const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.call_rounded));
    await tester.pump(const Duration(seconds: 3));
    expect(answers(), 0);
  });

  test('a chat waiting for the talent reply can still be opened', () {
    expect(_chat(status: 'pending', active: false).isOpen, isTrue);
    expect(_chat(status: 'confirmed', active: true).isOpen, isTrue);
    expect(_chat(status: 'confirmed', active: false).isOpen, isFalse);
    expect(_chat(status: 'completed', active: false).isOpen, isFalse);
  });
}
