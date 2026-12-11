import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_room_clock.dart';
import 'package:kongja/core/services/chat_service.dart';
import 'package:kongja/core/services/session_extension.dart';
import 'package:kongja/screens/shared/chat_timer.dart';
import 'package:kongja/screens/shared/extension_prompt.dart';

ChatRoomClock _clock({required bool pending}) {
  final requestedAt = DateTime.utc(2026, 12, 10, 10);
  return ChatRoomClock(
    status: 'confirmed',
    isActive: true,
    isPaid: true,
    endsAtLocal: DateTime.now().add(const Duration(minutes: 30)),
    canAnswerExtension: pending,
    extensionRequest: SessionExtensionRequest(
      status: pending ? 'pending' : 'accepted',
      coinAmount: 5,
      requestedAt: requestedAt,
      answerBy: DateTime.now().add(const Duration(minutes: 3)),
    ),
  );
}

Widget _bar(String roomId, {required bool isUser}) => MaterialApp(
  home: Scaffold(
    body: ChatTimerBar(key: ValueKey(roomId), roomId: roomId, isUser: isUser),
  ),
);

void main() {
  testWidgets('the talent can accept or reject in the chat bar', (
    tester,
  ) async {
    const roomId = 'room-bar-talent';
    // The popup was already shown (or missed): the bar still offers both.
    ExtensionPrompt.markAsked(
      roomId,
      DateTime.utc(2026, 12, 10, 10).toIso8601String(),
    );
    ChatService.roomClock(roomId).value = _clock(pending: true);
    await tester.pumpWidget(_bar(roomId, isUser: false));
    await tester.pump();

    expect(find.byKey(const Key('chat-extension-accept')), findsOneWidget);
    expect(find.byKey(const Key('chat-extension-reject')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no answer buttons for the user or once answered', (
    tester,
  ) async {
    const userRoom = 'room-bar-user';
    ChatService.roomClock(userRoom).value = _clock(pending: true);
    await tester.pumpWidget(_bar(userRoom, isUser: true));
    await tester.pump();
    expect(find.byKey(const Key('chat-extension-accept')), findsNothing);

    const doneRoom = 'room-bar-done';
    ChatService.roomClock(doneRoom).value = _clock(pending: false);
    await tester.pumpWidget(_bar(doneRoom, isUser: false));
    await tester.pump();
    expect(find.byKey(const Key('chat-extension-accept')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
