import 'package:kongja/core/utils/country_code.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../shared/chat_media.dart';
import '../shared/chat_scroll.dart';
import '../shared/chat_timer.dart';

import '../../core/auth/auth_session.dart';
import '../../core/config/api_config.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/chat_notification_service.dart';
import '../../core/services/chat_service.dart';
import '../shared/chat_reply.dart';
import '../user/user_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

class TalentChatScreen extends StatefulWidget {
  const TalentChatScreen({super.key, required this.session});

  final ChatSessionSummary session;

  @override
  State<TalentChatScreen> createState() => _TalentChatScreenState();
}

class _TalentChatScreenState extends State<TalentChatScreen>
    with ChatScrollFollow<TalentChatScreen> {
  @override
  ScrollController get chatScrollController => _scrollController;

  static const Duration _duplicateSendWindow = Duration(seconds: 20);

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessageData> _messages = [];
  final Set<String> _pendingMessageKeys = <String>{};
  final Set<String> _failedMessageKeys = <String>{};
  final Set<String> _readMessageKeys = <String>{};

  /// The message being replied to, shown above the text field.
  ChatMessageData? _replyingTo;
  final Map<String, GlobalKey> _messageKeys = {};
  String? _highlightedMessageId;
  final FocusNode _composerFocus = FocusNode();
  StreamSubscription<ChatMessageData>? _messageSubscription;
  StreamSubscription<ChatReadReceiptData>? _readReceiptSubscription;
  Timer? _pollingTimer;
  bool _isLoading = true;
  bool _isSending = false;
  String _lastMarkedReadMessageKey = '';

  String get _counterpartAccountId => widget.session.counterpartAccountId;
  String get _currentAccountId => AuthSession.instance.accountId.trim();

  @override
  void initState() {
    super.initState();
    initChatScroll();
    ChatNotificationService.instance.setActiveRoom(widget.session.roomId);
    ChatService.roomTicks(widget.session.roomId).addListener(_onTicksChanged);
    _subscribeRealtime();
    _loadMessages();
    _startPolling();
  }

  @override
  void dispose() {
    ChatNotificationService.instance.clearActiveRoom(widget.session.roomId);
    _pollingTimer?.cancel();
    _messageSubscription?.cancel();
    _readReceiptSubscription?.cancel();
    _messageController.dispose();
    _composerFocus.dispose();
    ChatService.roomTicks(
      widget.session.roomId,
    ).removeListener(_onTicksChanged);
    disposeChatScroll();
    _scrollController.dispose();
    super.dispose();
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _isSending) {
        return;
      }
      unawaited(_loadMessages(forceRefresh: true, showLoading: false));
    });
  }

  Future<void> _subscribeRealtime() async {
    await ChatService.realtime.connect();
    await ChatService.realtime.ensureRoomSubscription(widget.session.roomId);
    _messageSubscription = ChatService.realtime.messageStream.listen((event) {
      if (!mounted) {
        return;
      }

      if (event.roomId.isNotEmpty && event.roomId != widget.session.roomId) {
        return;
      }

      // Counted on the jump button when it is new and from the other side.
      final isNewIncoming =
          !_isTalentMessage(event) &&
          !_messages.any(
            (message) =>
                message.id == event.id ||
                (event.clientMessageId.isNotEmpty &&
                    message.clientMessageId == event.clientMessageId),
          );
      setState(() {
        _upsertMessage(
          ChatMessageData(
            id: event.id,
            roomId: widget.session.roomId,
            text: event.text,
            senderRole: event.senderRole,
            senderAccountId: event.senderAccountId,
            timestampLabel: event.timestampLabel,
            createdAt: event.createdAt,
            roomStatus: event.roomStatus,
            clientMessageId: event.clientMessageId,
            messageType: event.messageType,
            media: event.media,
            caption: event.caption,
            replyTo: event.replyTo,
          ),
        );
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      });
      if (!_isTalentMessage(event)) {
        unawaited(_markRoomReadIfNeeded());
      }
      followLatest(newIncoming: isNewIncoming ? 1 : 0);
    });
    _readReceiptSubscription = ChatService.realtime.readReceiptStream.listen((
      event,
    ) {
      if (!mounted || event.roomId != widget.session.roomId) {
        return;
      }

      setState(() {
        _applyReadReceipt(event);
      });
    });
  }

  Future<void> _loadMessages({
    bool forceRefresh = false,
    bool showLoading = true,
  }) async {
    if (showLoading) {
      setState(() => _isLoading = true);
    }
    try {
      final messages = await ChatService.getMessages(
        widget.session.roomId,
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      final knownIds = _messages.map((message) => message.id).toSet();
      setState(() {
        final mergedMessages = _mergeFetchedMessages(messages);
        _messages
          ..clear()
          ..addAll(
            mergedMessages..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
          );
        _reconcileMessageStates();
        _isLoading = false;
      });
      unawaited(_markRoomReadIfNeeded(messages: messages));
      followLatest(
        newIncoming: _messages
            .where(
              (message) =>
                  !knownIds.contains(message.id) && !_isTalentMessage(message),
            )
            .length,
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Failed to load messages: $error', 'Gagal memuat pesan: $error'),
          ),
        ),
      );
    }
  }

  Future<void> _retryMessage(ChatMessageData failedMessage) async {
    if (_isSending) {
      return;
    }

    final messageKey = _messageKeyOf(failedMessage);
    setState(() {
      _isSending = true;
      _markPending(messageKey);
    });
    _scheduleScrollToLatest();

    try {
      final sentMessage = await ChatService.sendMessage(
        widget.session.roomId,
        failedMessage.text,
        clientMessageId: failedMessage.clientMessageId,
        replyToMessageId: failedMessage.replyTo?.id,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _markSent(messageKey);
        _upsertMessage(
          ChatMessageData(
            id: sentMessage.id,
            roomId: widget.session.roomId,
            text: sentMessage.text,
            senderRole: sentMessage.senderRole,
            senderAccountId: sentMessage.senderAccountId,
            timestampLabel: sentMessage.timestampLabel,
            createdAt: sentMessage.createdAt,
            roomStatus: sentMessage.roomStatus,
            clientMessageId: sentMessage.clientMessageId,
            messageType: sentMessage.messageType,
            media: sentMessage.media,
            caption: sentMessage.caption,
            replyTo: sentMessage.replyTo,
          ),
        );
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _isSending = false;
      });
      _scheduleScrollToLatest();
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _markFailed(messageKey);
        _isSending = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _markFailed(messageKey);
        _isSending = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to resend the message: $error',
              'Gagal mengirim ulang pesan: $error',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _pickAndSendImage() async {
    final draft = await pickChatImage(context);
    if (draft != null) {
      await _sendMedia(draft);
    }
  }

  Future<void> _recordAndSendVoice() async {
    final draft = await recordVoiceNote(context);
    if (draft != null) {
      await _sendMedia(draft);
    }
  }

  /// Photos and voice notes upload over HTTP; the reply is added at once
  /// and the socket copy of it is merged by id.
  Future<void> _sendMedia(ChatMediaDraft draft) async {
    if (widget.session.roomId.isEmpty || _isSending) {
      return;
    }
    setState(() => _isSending = true);
    try {
      final message = await ChatService.sendMedia(
        widget.session.roomId,
        type: draft.type,
        filePath: draft.path,
        mimeType: draft.mimeType,
        durationSeconds: draft.durationSeconds,
        clientMessageId: 'media-${DateTime.now().microsecondsSinceEpoch}',
        replyToMessageId: _takeReplyId(),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _upsertMessage(message);
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      });
      _scheduleScrollToLatest();
    } on AuthServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Failed to send the file. Please try again.',
                'Gagal mengirim berkas. Coba lagi.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _sendMessage() async {
    final draft = _messageController.text.trim();
    if (draft.isEmpty || _isSending) {
      return;
    }

    if (_shouldSuppressDuplicateSend(draft)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The same message was just sent.',
              'Pesan yang sama baru saja dikirim.',
            ),
          ),
        ),
      );
      return;
    }

    final reply = _replyingTo;
    final clientMessageId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    final optimisticMessage = ChatMessageData(
      id: clientMessageId,
      roomId: widget.session.roomId,
      text: draft,
      senderRole: 'talent',
      senderAccountId: _currentAccountId,
      timestampLabel: _timeLabel(DateTime.now()),
      createdAt: DateTime.now(),
      roomStatus: widget.session.status,
      clientMessageId: clientMessageId,
      replyTo: reply == null ? null : ChatReplyPreview.of(reply),
    );

    _messageController.clear();
    _replyingTo = null;
    setState(() {
      _isSending = true;
      _markPending(clientMessageId);
      _upsertMessage(optimisticMessage);
      _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    });
    _scheduleScrollToLatest();
    try {
      final sentMessage = await ChatService.sendMessage(
        widget.session.roomId,
        draft,
        clientMessageId: clientMessageId,
        replyToMessageId: reply?.id,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _markSent(clientMessageId);
        _upsertMessage(
          ChatMessageData(
            id: sentMessage.id,
            roomId: widget.session.roomId,
            text: sentMessage.text,
            senderRole: sentMessage.senderRole,
            senderAccountId: sentMessage.senderAccountId,
            timestampLabel: sentMessage.timestampLabel,
            createdAt: sentMessage.createdAt,
            roomStatus: sentMessage.roomStatus,
            clientMessageId: sentMessage.clientMessageId,
            messageType: sentMessage.messageType,
            media: sentMessage.media,
            caption: sentMessage.caption,
            replyTo: sentMessage.replyTo,
          ),
        );
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _isSending = false;
      });
      _scheduleScrollToLatest();
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _markFailed(clientMessageId);
        _isSending = false;
      });
      _messageController.text = draft;
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: _messageController.text.length),
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _markFailed(clientMessageId);
        _isSending = false;
      });
      _messageController.text = draft;
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: _messageController.text.length),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to send the message: $error',
              'Gagal mengirim pesan: $error',
            ),
          ),
        ),
      );
    }
  }

  void _upsertMessage(ChatMessageData nextMessage) {
    final existingIndex = _messages.indexWhere(
      (message) =>
          message.id == nextMessage.id ||
          (nextMessage.clientMessageId.isNotEmpty &&
              message.clientMessageId == nextMessage.clientMessageId),
    );

    if (existingIndex >= 0) {
      _messages[existingIndex] = nextMessage;
      return;
    }

    _messages.add(nextMessage);
  }

  void _markPending(String messageKey) {
    _failedMessageKeys.remove(messageKey);
    _pendingMessageKeys.add(messageKey);
  }

  void _markSent(String messageKey) {
    _pendingMessageKeys.remove(messageKey);
    _failedMessageKeys.remove(messageKey);
  }

  void _markFailed(String messageKey) {
    _pendingMessageKeys.remove(messageKey);
    _failedMessageKeys.add(messageKey);
  }

  void _reconcileMessageStates() {
    final activeKeys = _messages.map(_messageKeyOf).toSet();
    _pendingMessageKeys.removeWhere((key) => !activeKeys.contains(key));
    _failedMessageKeys.removeWhere((key) => !activeKeys.contains(key));
    _readMessageKeys.removeWhere((key) => !activeKeys.contains(key));
  }

  String _messageKeyOf(ChatMessageData message) {
    final clientMessageId = message.clientMessageId.trim();
    if (clientMessageId.isNotEmpty) {
      return clientMessageId;
    }
    return message.id;
  }

  _OutgoingMessageState _outgoingStateFor(ChatMessageData message) {
    final messageKey = _messageKeyOf(message);
    if (_failedMessageKeys.contains(messageKey)) {
      return _OutgoingMessageState.failed;
    }
    if (_pendingMessageKeys.contains(messageKey)) {
      return _OutgoingMessageState.pending;
    }
    // Ticks from the server: on their phone (two grey), read (two blue).
    return switch (outgoingStateFrom(
      ChatService.roomTicks(widget.session.roomId).value,
      message,
    )) {
      ChatOutgoingState.read => _OutgoingMessageState.read,
      ChatOutgoingState.delivered => _OutgoingMessageState.delivered,
      _ => _OutgoingMessageState.sent,
    };
  }

  bool _shouldSuppressDuplicateSend(String draft) {
    final normalizedDraft = draft.trim();
    if (normalizedDraft.isEmpty) {
      return false;
    }

    ChatMessageData? latestOutgoing;
    ChatMessageData? latestIncoming;
    for (final message in _messages) {
      if (_isTalentMessage(message)) {
        if (latestOutgoing == null ||
            message.createdAt.isAfter(latestOutgoing.createdAt)) {
          latestOutgoing = message;
        }
      } else if (latestIncoming == null ||
          message.createdAt.isAfter(latestIncoming.createdAt)) {
        latestIncoming = message;
      }
    }

    if (latestOutgoing == null) {
      return false;
    }

    final sameText = latestOutgoing.text.trim() == normalizedDraft;
    final recentEnough =
        DateTime.now().difference(latestOutgoing.createdAt) <=
        _duplicateSendWindow;
    final hasIncomingAfterOutgoing =
        latestIncoming != null &&
        latestIncoming.createdAt.isAfter(latestOutgoing.createdAt);
    return sameText && recentEnough && !hasIncomingAfterOutgoing;
  }

  List<ChatMessageData> _mergeFetchedMessages(
    List<ChatMessageData> fetchedMessages,
  ) {
    final mergedMessages = <ChatMessageData>[...fetchedMessages];
    final existingKeys = <String>{
      for (final message in mergedMessages) _messageKeyOf(message),
    };

    for (final localMessage in _messages) {
      final localState = _outgoingStateFor(localMessage);
      final shouldKeepLocal =
          localState == _OutgoingMessageState.pending ||
          localState == _OutgoingMessageState.failed;
      final messageKey = _messageKeyOf(localMessage);
      if (!shouldKeepLocal || existingKeys.contains(messageKey)) {
        continue;
      }
      mergedMessages.add(localMessage);
      existingKeys.add(messageKey);
    }

    return mergedMessages;
  }

  void _applyReadReceipt(ChatReadReceiptData receipt) {
    ChatMessageData? boundaryMessage;
    if (receipt.lastReadMessageId.trim().isNotEmpty) {
      for (final message in _messages) {
        if (message.id == receipt.lastReadMessageId) {
          boundaryMessage = message;
          break;
        }
      }
    }

    final boundaryTime = boundaryMessage?.createdAt ?? receipt.readAt;
    for (final message in _messages) {
      if (!_isTalentMessage(message)) {
        continue;
      }
      if (!message.createdAt.isAfter(boundaryTime)) {
        _readMessageKeys.add(_messageKeyOf(message));
      }
    }
  }

  String _timeLabel(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Widget _buildAvatar(String imageUrl, String name) {
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
    final resolvedImageUrl = ApiConfig.resolveExternalUrl(imageUrl);
    final provider = _isDisplayableNetworkUrl(resolvedImageUrl)
        ? NetworkImage(resolvedImageUrl)
        : null;

    return CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFFF4E4D3),
      backgroundImage: provider,
      child: provider == null
          ? Text(
              initial,
              style: const TextStyle(
                color: Color(0xFF8A573A),
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );
  }

  bool _isDisplayableNetworkUrl(String value) {
    final parsed = Uri.tryParse(value);
    if (parsed == null) {
      return false;
    }

    return parsed.hasScheme &&
        (parsed.scheme == 'http' || parsed.scheme == 'https') &&
        parsed.host.trim().isNotEmpty;
  }

  Future<void> _markRoomReadIfNeeded({List<ChatMessageData>? messages}) async {
    final source = messages ?? _messages;
    ChatMessageData? latestIncomingMessage;
    for (final message in source) {
      if (_isTalentMessage(message)) {
        continue;
      }
      if (latestIncomingMessage == null ||
          message.createdAt.isAfter(latestIncomingMessage.createdAt)) {
        latestIncomingMessage = message;
      }
    }

    if (latestIncomingMessage == null) {
      return;
    }

    final nextMessageKey = _messageKeyOf(latestIncomingMessage);
    if (nextMessageKey == _lastMarkedReadMessageKey) {
      return;
    }

    try {
      await ChatService.realtime.markRoomRead(widget.session.roomId);
      _lastMarkedReadMessageKey = nextMessageKey;
    } catch (_) {
      // Ignore read receipt failures; polling or the next incoming message will retry.
    }
  }

  /// After sending: down to the latest message.
  void _scheduleScrollToLatest() => scrollToLatest();

  @override
  Widget build(BuildContext context) {
    final userName = widget.session.counterpartName.trim().isNotEmpty
        ? widget.session.counterpartName
        : tr('User', 'Pengguna');
    final statusLabel = widget.session.status.trim().isNotEmpty
        ? widget.session.status
        : 'active';
    final avatarUrl = widget.session.counterpartAvatarUrl.trim().isNotEmpty
        ? widget.session.counterpartAvatarUrl
        : '';
    final countryCode = countryCodeFor(
      code: widget.session.counterpartCountryCode,
      country: widget.session.counterpartCountry,
    );

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF8A573A), Color(0xFFB17443)],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.chevron_left_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _buildAvatar(avatarUrl, userName),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: UserFlagBadge(
                          countryCode: countryCode,
                          size: 22,
                          borderWidth: 2,
                          innerPadding: 2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          tr(
                            'Room status $statusLabel',
                            'Status ruang $statusLabel',
                          ),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x8A6C422A),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.session.lastMessageTimeLabel,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.session.roomId.isNotEmpty)
              ChatTimerBar(roomId: widget.session.roomId, isUser: false),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: _isLoading
                        ? const SkeletonChat()
                        : _messages.isEmpty
                        ? Center(
                            child: Text(
                              tr(
                                'No messages from the user in this room yet.',
                                'Belum ada pesan dari pengguna di ruang ini.',
                              ),
                              style: TextStyle(color: Color(0xFF8B837D)),
                            ),
                          )
                        : SkeletonRefresh(
                            skeleton: const SkeletonChat(),
                            onRefresh: () => _loadMessages(
                              forceRefresh: true,
                              showLoading: false,
                            ),
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                20,
                                16,
                                16,
                              ),
                              itemCount: _messages.length,
                              itemBuilder: (context, index) {
                                final message = _messages[index];
                                final isTalent = _isTalentMessage(message);
                                final outgoingState = isTalent
                                    ? _outgoingStateFor(message)
                                    : null;
                                return _wrapBubble(
                                  message,
                                  Align(
                                    alignment: isTalent
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: GestureDetector(
                                      onLongPress: _isUnsent(message)
                                          ? null
                                          : () => _showMessageActions(message),
                                      onTap:
                                          isTalent &&
                                              outgoingState ==
                                                  _OutgoingMessageState.failed
                                          ? () => _retryMessage(message)
                                          : null,
                                      child: Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 14,
                                        ),
                                        constraints: const BoxConstraints(
                                          maxWidth: 280,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isTalent
                                              ? const Color(0xFF2C2A29)
                                              : Colors.white,
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(22),
                                            topRight: const Radius.circular(22),
                                            bottomLeft: Radius.circular(
                                              isTalent ? 22 : 6,
                                            ),
                                            bottomRight: Radius.circular(
                                              isTalent ? 6 : 22,
                                            ),
                                          ),
                                          boxShadow: isTalent
                                              ? null
                                              : const [
                                                  BoxShadow(
                                                    color: Color(0x10000000),
                                                    blurRadius: 8,
                                                    offset: Offset(0, 2),
                                                  ),
                                                ],
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (message.replyTo != null)
                                              ChatReplyQuote(
                                                reply: message.replyTo!,
                                                authorName: _replyAuthor(
                                                  message.replyTo!,
                                                ),
                                                onDark: isTalent,
                                                onTap: () => _jumpToMessage(
                                                  message.replyTo!.id,
                                                ),
                                              ),
                                            ChatMessageContent(
                                              message: message,
                                              mine: isTalent,
                                              textStyle: TextStyle(
                                                color: isTalent
                                                    ? Colors.white
                                                    : const Color(0xFF2B2826),
                                                fontSize: 15,
                                              ),
                                            ),
                                            if (isTalent &&
                                                outgoingState ==
                                                    _OutgoingMessageState
                                                        .failed)
                                              Padding(
                                                padding: EdgeInsets.only(
                                                  top: 6,
                                                ),
                                                child: Text(
                                                  tr(
                                                    'Tap to resend',
                                                    'Ketuk untuk kirim ulang',
                                                  ),
                                                  style: TextStyle(
                                                    color: Color(0xFFFFC9C9),
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                            const SizedBox(height: 8),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  message.timestampLabel,
                                                  style: TextStyle(
                                                    color: isTalent
                                                        ? Colors.white70
                                                        : const Color(
                                                            0xFF8B837D,
                                                          ),
                                                    fontSize: 11,
                                                  ),
                                                ),
                                                if (isTalent) ...[
                                                  const SizedBox(width: 6),
                                                  _buildOutgoingStatusIcon(
                                                    outgoingState!,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 12,
                    child: jumpToLatestButton(),
                  ),
                ],
              ),
            ),
            if (_replyingTo != null)
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: ChatReplyComposerBar(
                  reply: ChatReplyPreview.of(_replyingTo!),
                  authorName: _replyAuthor(ChatReplyPreview.of(_replyingTo!)),
                  onClose: () => setState(() => _replyingTo = null),
                ),
              ),
            ChatComposerGate(
              roomId: widget.session.roomId,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE9E4DE))),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tr('Send photo', 'Kirim foto'),
                      onPressed: _isSending ? null : _pickAndSendImage,
                      icon: const Icon(
                        Icons.image_outlined,
                        color: Color(0xFF4C4844),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Voice message', 'Pesan suara'),
                      onPressed: _isSending ? null : _recordAndSendVoice,
                      icon: const Icon(
                        Icons.mic_none_rounded,
                        color: Color(0xFF4C4844),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        focusNode: _composerFocus,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: tr('Type a message...', 'Ketik pesan...'),
                          filled: true,
                          fillColor: const Color(0xFFF4F4F4),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _sendMessage,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2C2A29),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(84, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: _isSending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Text(tr('Send', 'Kirim')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isTalentMessage(ChatMessageData message) {
    return ChatService.isMessageFromCurrentActor(
      message,
      counterpartAccountId: _counterpartAccountId,
    );
  }

  Widget _buildOutgoingStatusIcon(_OutgoingMessageState state) {
    return ChatTickIcon(
      state: switch (state) {
        _OutgoingMessageState.pending => ChatOutgoingState.pending,
        _OutgoingMessageState.sent => ChatOutgoingState.sent,
        _OutgoingMessageState.delivered => ChatOutgoingState.delivered,
        _OutgoingMessageState.read => ChatOutgoingState.read,
        _OutgoingMessageState.failed => ChatOutgoingState.failed,
      },
    );
  }

  void _onTicksChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  String _replyAuthor(ChatReplyPreview reply) => replyAuthorName(
    reply,
    myAccountId: AuthSession.instance.accountId.trim(),
    myRole: 'talent',
    counterpartName: widget.session.counterpartName,
  );

  bool _isUnsent(ChatMessageData message) {
    final key = _messageKeyOf(message);
    return _pendingMessageKeys.contains(key) ||
        _failedMessageKeys.contains(key) ||
        message.id.startsWith('local-') ||
        message.id.startsWith('media-');
  }

  /// Starts a reply to [message], like WhatsApp.
  void _startReply(ChatMessageData message) {
    if (_isUnsent(message)) {
      return;
    }
    setState(() => _replyingTo = message);
    _composerFocus.requestFocus();
  }

  /// The id to reply to, and the reply bar closes.
  String? _takeReplyId() {
    final reply = _replyingTo;
    if (reply == null) {
      return null;
    }
    setState(() => _replyingTo = null);
    return reply.id;
  }

  Future<void> _showMessageActions(ChatMessageData message) =>
      showChatMessageActions(
        context,
        message: message,
        onReply: () => _startReply(message),
      );

  /// Scrolls to the quoted message and lights it up for a moment.
  Future<void> _jumpToMessage(String messageId) async {
    markReadingOlder();
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The original message is not available.',
              'Pesan aslinya tidak tersedia.',
            ),
          ),
        ),
      );
      return;
    }
    var target = _messageKeys[messageId]?.currentContext;
    if (target == null && _scrollController.hasClients) {
      // Not built yet: jump near it first, then find it exactly.
      final position = _scrollController.position;
      final last = _messages.length > 1 ? _messages.length - 1 : 1;
      _scrollController.jumpTo(
        (position.maxScrollExtent * index / last).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
      target = _messageKeys[messageId]?.currentContext;
    }
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.3,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
    if (!mounted) {
      return;
    }
    setState(() => _highlightedMessageId = messageId);
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && _highlightedMessageId == messageId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  /// A bubble that can be swiped right to reply and lights up when a quote
  /// jumps to it.
  Widget _wrapBubble(ChatMessageData message, Widget bubble) {
    return KeyedSubtree(
      key: _messageKeys.putIfAbsent(message.id, GlobalKey.new),
      child: SwipeToReply(
        enabled: !_isUnsent(message),
        onReply: () => _startReply(message),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          color: _highlightedMessageId == message.id
              ? const Color(0x40F3C892)
              : Colors.transparent,
          child: bubble,
        ),
      ),
    );
  }
}

enum _OutgoingMessageState { pending, sent, delivered, read, failed }
