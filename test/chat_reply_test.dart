import 'package:kongja/screens/shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/screens/shared/chat_reply.dart';
import 'package:kongja/screens/shared/session_billing.dart';

void main() {
  final sentAt = DateTime.utc(2030, 1, 1, 12);
  ChatMessageData message({DateTime? at}) => ChatMessageData(
    id: 'm1',
    roomId: 'r1',
    text: 'Halo',
    senderRole: 'user',
    senderAccountId: 'u1',
    timestampLabel: '12:00',
    createdAt: at ?? sentAt,
    roomStatus: 'confirmed',
    clientMessageId: '',
  );

  group('ticks', () {
    test('one tick until the other phone has it', () {
      expect(
        outgoingStateFrom(const ChatTicks(), message()),
        ChatOutgoingState.sent,
      );
      // Delivered up to an earlier message only: still one tick.
      expect(
        outgoingStateFrom(
          ChatTicks(deliveredAt: sentAt.subtract(const Duration(seconds: 1))),
          message(),
        ),
        ChatOutgoingState.sent,
      );
    });

    test('two grey ticks when delivered, blue when read', () {
      expect(
        outgoingStateFrom(ChatTicks(deliveredAt: sentAt), message()),
        ChatOutgoingState.delivered,
      );
      expect(
        outgoingStateFrom(ChatTicks(readAt: sentAt), message()),
        ChatOutgoingState.read,
      );
    });

    test('ticks only move forward, and read counts as delivered', () {
      final later = sentAt.add(const Duration(minutes: 1));
      final ticks = const ChatTicks()
          .merge(readAt: later)
          .merge(deliveredAt: sentAt, readAt: sentAt);
      expect(ticks.readAt, later);
      expect(ticks.deliveredAt, later);
    });
  });

  test('a reply carries the quoted message from the server', () {
    final parsed = ChatService.parseMessageForTest({
      'id': 'm2',
      'room_id': 'r1',
      'sender_account_id': 't1',
      'sender_role': 'talent',
      'message_type': 'text',
      'content': 'Jam 8 malam',
      'created_at': '2030-01-01T12:01:00.000Z',
      'reply_to': {
        'id': 'm1',
        'sender_account_id': 'u1',
        'sender_role': 'user',
        'message_type': 'text',
        'content': 'Jam berapa bisa?',
      },
    })!;
    expect(parsed.replyTo!.id, 'm1');
    expect(parsed.replyTo!.text, 'Jam berapa bisa?');
    expect(
      replyAuthorName(
        parsed.replyTo!,
        myAccountId: 'u1',
        myRole: 'user',
        counterpartName: 'Talent A',
      ),
      'Anda',
    );
    expect(
      replyAuthorName(
        parsed.replyTo!,
        myAccountId: 't1',
        myRole: 'talent',
        counterpartName: 'User B',
      ),
      'User B',
    );
  });

  testWidgets('swiping a bubble to the right starts a reply', (tester) async {
    var replied = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwipeToReply(
            onReply: () => replied++,
            child: const SizedBox(width: 200, height: 60, child: Text('Halo')),
          ),
        ),
      ),
    );
    // A short swipe does nothing; a long one replies.
    await tester.drag(find.text('Halo'), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(replied, 0);
    await tester.drag(find.text('Halo'), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(replied, 1);
  });

  testWidgets('a new session shows the latest price and the old one', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ChatReorderPriceBox(
            quote: ChatReorderQuote(
              price: 250,
              previousPrice: 200,
              balance: 100,
              isFree: false,
            ),
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate((w) => w is CoinText && w.data == '🪙 250 koin'),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((w) => w is CoinText && w.data == '🪙 200 koin'),
      findsOneWidget,
    );
    expect(
      find.text('Talent menaikkan harga sejak sesi terakhirmu.'),
      findsOneWidget,
    );
    expect(find.text('Koin tidak cukup. Isi ulang dulu.'), findsOneWidget);
  });
}
