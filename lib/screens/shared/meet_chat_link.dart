import 'package:flutter/material.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/chat_service.dart';
import '../../shared/demo_schedule_store.dart';
import '../talent/talent_chat_screen.dart';
import '../user/chat_screen.dart';

/// The meetup's own chat as a chat-list entry, so the normal chat page can
/// open it. It is a separate, free room, not a paid chat.
ChatSessionSummary meetChatSession(
  DemoMeetRequest request, {
  required bool isUser,
}) {
  return ChatSessionSummary(
    roomId: request.chatRoomId ?? '',
    counterpartName: isUser ? request.hostName : request.userName,
    counterpartAvatarUrl: isUser ? '' : request.userAvatar,
    counterpartAccountId: isUser
        ? request.talentAccountId
        : request.userAccountId,
    counterpartCountry: '',
    counterpartCountryCode: '',
    counterpartRole: isUser ? 'talent' : 'user',
    channelType: 'chat',
    lastMessageText: '',
    lastMessageTimeLabel: '',
    isActiveNow: request.isChatOpen,
    status: request.isChatOpen ? 'active' : 'completed',
    unreadCount: 0,
    isMeetChat: true,
  );
}

/// "Buka chat meetup" while it is open; before that, when it opens.
Widget? meetChatButton(
  BuildContext context,
  DemoMeetRequest request, {
  required bool isUser,
}) {
  if (request.chatRoomId == null) {
    return null;
  }
  if (request.isChatUpcoming) {
    final opens = request.chatOpensAt!.toLocal();
    final label =
        '${formatDemoDate(opens)} ${opens.hour.toString().padLeft(2, '0')}:${opens.minute.toString().padLeft(2, '0')}';
    return OutlinedButton.icon(
      key: ValueKey('meet-chat-${request.id}'),
      onPressed: null,
      icon: const Icon(Icons.schedule_rounded, size: 18),
      label: Text(tr('Chat opens $label', 'Chat dibuka $label')),
    );
  }
  if (!request.isChatOpen) {
    return null;
  }
  return FilledButton.icon(
    key: ValueKey('meet-chat-${request.id}'),
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/meet-chat'),
        builder: (_) => isUser
            ? ChatScreen(session: meetChatSession(request, isUser: true))
            : TalentChatScreen(
                session: meetChatSession(request, isUser: false),
              ),
      ),
    ),
    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
    label: Text(tr('Open meetup chat', 'Buka chat meetup')),
  );
}
