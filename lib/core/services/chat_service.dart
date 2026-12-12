import 'package:kongja/core/utils/country_code.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/auth_session.dart';
import '../config/api_config.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'chat_room_clock.dart';
import 'package:flutter/foundation.dart';
import '../l10n/app_language.dart';

class ChatService {
  ChatService._();

  static const Duration _sessionCacheMaxAge = Duration(minutes: 1);
  static final ChatRealtimeClient realtime = ChatRealtimeClient.instance;

  static bool _shouldRefreshSocketSession(String message) {
    final normalized = message.trim().toLowerCase();
    return normalized.contains('jwt expired') ||
        normalized.contains('socket session is not authenticated') ||
        normalized.contains('unauthorized socket');
  }

  static Future<T> _retryWithFreshRealtimeSession<T>(
    Future<T> Function() action,
  ) async {
    final refreshed = await AuthSession.instance.refreshSession();
    if (!refreshed) {
      throw AuthServiceException(
        tr(
          'Your session has expired. Please sign in again.',
          'Sesi masuk sudah berakhir. Silakan masuk ulang.',
        ),
      );
    }

    realtime.disconnect();
    return action();
  }

  static Future<ChatSessionSummary> createChatRoom({
    required String talentAccountId,
    int durationMinutes = 60,
    int? expectedCoinAmount,
  }) async {
    final reusableSession = await _findReusableChatSession(
      talentAccountId: talentAccountId,
    );
    if (reusableSession != null) {
      return reusableSession;
    }

    final response = await ApiClient.postJson(
      '/meet-requests',
      body: {
        'talent_account_id': talentAccountId,
        'channel_type': 'chat',
        'duration_minutes': durationMinutes,
        'expected_coin_amount': ?expectedCoinAmount,
      },
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Never fall back to an ended chat: it can no longer be written in.
      final existingSession = await _findExistingChatSession(
        counterpartAccountId: talentAccountId,
      );
      if (existingSession != null && existingSession.isOpen) {
        return existingSession;
      }

      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr(
            'Failed to create the chat room',
            'Gagal membuat ruang obrolan',
          ),
        ),
      );
    }

    invalidateSessionCache();

    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final directSession = _parseSessionFromAny(decoded);
    if (directSession != null && directSession.roomId.isNotEmpty) {
      return directSession;
    }

    final existingSession = await _findExistingChatSession(
      counterpartAccountId: talentAccountId,
    );
    if (existingSession != null) {
      return existingSession;
    }

    throw AuthServiceException(
      tr(
        'The chat room was created, but its data was not found.',
        'Ruang obrolan berhasil dibuat tetapi data ruang tidak ditemukan.',
      ),
    );
  }

  static Future<ChatSessionSummary> createCallSession({
    required String talentAccountId,
    required String channelType,
    int durationMinutes = 60,
  }) async {
    final trimmedTalentAccountId = talentAccountId.trim();
    final normalizedChannelType = _normalizeChannelType(channelType);
    final requestChannelType = normalizedChannelType == 'voice'
        ? 'telephone'
        : normalizedChannelType;
    if (trimmedTalentAccountId.isEmpty) {
      throw AuthServiceException(
        tr('Talent ID not found.', 'ID talent tidak ditemukan.'),
      );
    }

    if (normalizedChannelType != 'voice' && normalizedChannelType != 'video') {
      throw AuthServiceException(
        tr(
          'Call type "$channelType" is not supported yet.',
          'Jenis panggilan "$channelType" belum didukung.',
        ),
      );
    }

    final response = await ApiClient.postJson(
      '/meet-requests',
      body: {
        'talent_account_id': trimmedTalentAccountId,
        'channel_type': requestChannelType,
        'duration_minutes': durationMinutes,
      },
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr(
            'Failed to create the ${normalizedChannelType == 'voice' ? 'voice call' : 'video call'} session',
            'Gagal membuat sesi ${normalizedChannelType == 'voice' ? 'panggilan suara' : 'panggilan video'}',
          ),
        ),
      );
    }

    invalidateSessionCache();

    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final directSession = _parseSessionFromAny(decoded);
    if (directSession != null && directSession.roomId.isNotEmpty) {
      return directSession;
    }

    final sessions = await getChatSessions(forceRefresh: true);
    for (final session in sessions) {
      if (session.counterpartAccountId == trimmedTalentAccountId &&
          _normalizeChannelType(session.channelType) == normalizedChannelType) {
        return session;
      }
    }

    throw AuthServiceException(
      tr(
        'The ${normalizedChannelType == 'voice' ? 'voice call' : 'video call'} session was created, but its data was not found.',
        'Sesi ${normalizedChannelType == 'voice' ? 'panggilan suara' : 'panggilan video'} berhasil dibuat tetapi data sesi tidak ditemukan.',
      ),
    );
  }

  static Future<List<ChatSessionSummary>> getChatSessions({
    bool forceRefresh = false,
  }) async {
    final decoded = await ApiClient.getJson(
      '/chat-sessions',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: _sessionCacheMaxAge,
    );

    return _parseSessionList(decoded);
  }

  static Future<List<ChatMessageData>> getMessages(
    String roomId, {
    bool forceRefresh = false,
  }) async {
    final decoded = await ApiClient.getJson(
      '/chat/$roomId/messages',
      useCache: false,
      forceRefresh: forceRefresh,
    );

    if (decoded is Map<String, dynamic>) {
      final meta = decoded['meta'];
      final clock = ChatRoomClock.fromRoom(
        meta is Map ? meta['room'] : null,
        receivedAt: DateTime.now(),
      );
      if (clock != null) {
        final notifier = roomClock(roomId);
        notifier.value = clock.settle(notifier.value);
      }
      final room = meta is Map ? meta['room'] : null;
      if (room is Map) {
        updateTicks(
          roomId,
          deliveredAt: _optionalDate(room['counterpart_last_delivered_at']),
          readAt: _optionalDate(room['counterpart_last_read_at']),
        );
      }
    }

    return _parseMessageList(decoded);
  }

  static final Map<String, ValueNotifier<ChatTicks>> _roomTicks = {};

  /// How far the other side has this room's messages, for the ticks.
  static ValueNotifier<ChatTicks> roomTicks(String roomId) => _roomTicks
      .putIfAbsent(roomId, () => ValueNotifier<ChatTicks>(const ChatTicks()));

  static void updateTicks(
    String roomId, {
    DateTime? deliveredAt,
    DateTime? readAt,
  }) {
    if (roomId.isEmpty || (deliveredAt == null && readAt == null)) {
      return;
    }
    final notifier = roomTicks(roomId);
    notifier.value = notifier.value.merge(
      deliveredAt: deliveredAt,
      readAt: readAt,
    );
  }

  static DateTime? _optionalDate(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : DateTime.tryParse(text);
  }

  /// This phone received messages (a push while closed, or the app opened):
  /// tells the server, which shows the senders two grey ticks.
  static Future<void> markDelivered({String? roomId}) async {
    try {
      await ApiClient.postJson(
        '/chat/delivered',
        body: <String, dynamic>{
          if (roomId != null && roomId.isNotEmpty) 'room_id': roomId,
        },
        authorized: true,
      );
    } catch (_) {
      // Best effort: opening the app marks them delivered too.
    }
  }

  static final Map<String, ValueNotifier<ChatRoomClock?>> _roomClocks = {};

  /// Time left in a chat room, refreshed each time its messages load.
  static ValueNotifier<ChatRoomClock?> roomClock(String roomId) => _roomClocks
      .putIfAbsent(roomId, () => ValueNotifier<ChatRoomClock?>(null));

  /// Sends a photo (`image`) or voice note (`voice`) file.
  static Future<ChatMessageData> sendMedia(
    String roomId, {
    required String type,
    required String filePath,
    required String mimeType,
    String caption = '',
    int? durationSeconds,
    String? clientMessageId,
    String? replyToMessageId,
  }) async {
    final response = await ApiClient.postMultipart(
      '/chat/$roomId/media',
      fileField: 'file',
      filePath: filePath,
      contentType: mimeType,
      fields: {
        'message_type': type,
        if (caption.trim().isNotEmpty) 'caption': caption.trim(),
        if (durationSeconds != null) 'duration_seconds': '$durationSeconds',
        if (clientMessageId != null) 'client_message_id': clientMessageId,
        'reply_to_message_id': ?replyToMessageId,
      },
    );
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final message = _parseMessageFromAny(decoded);
      if (message != null) {
        invalidateSessionCache();
        return message;
      }
    }
    final error = decoded is Map ? decoded['message'] : null;
    throw AuthServiceException(
      error is String && error.isNotEmpty
          ? error
          : error is List && error.isNotEmpty
          ? error.join('\n')
          : response.statusCode == 413
          ? tr('File is too large', 'Berkas terlalu besar')
          : tr('Failed to send the file', 'Gagal mengirim berkas'),
    );
  }

  static Future<ChatMessageData> sendMessage(
    String roomId,
    String message, {
    String? clientMessageId,
    String? replyToMessageId,
  }) async {
    await realtime.ensureRoomSubscription(roomId);

    try {
      final realtimeMessage = await realtime.sendMessage(
        roomId,
        message,
        clientMessageId: clientMessageId,
        replyToMessageId: replyToMessageId,
      );
      invalidateSessionCache();
      return realtimeMessage;
    } on AuthServiceException catch (error) {
      if (_shouldRefreshSocketSession(error.message)) {
        final retriedRealtimeMessage = await _retryWithFreshRealtimeSession(
          () => realtime.sendMessage(
            roomId,
            message,
            clientMessageId: clientMessageId,
            replyToMessageId: replyToMessageId,
          ),
        );
        invalidateSessionCache();
        return retriedRealtimeMessage;
      }
      if (_shouldReactivateRoom(error.message)) {
        await reactivateRoom(roomId);
        final retriedRealtimeMessage = await realtime.sendMessage(
          roomId,
          message,
          clientMessageId: clientMessageId,
          replyToMessageId: replyToMessageId,
        );
        invalidateSessionCache();
        return retriedRealtimeMessage;
      }
      rethrow;
    }

    // Kode lama fallback ke REST endpoint (disimpan untuk rollback jika diperlukan):
    /*
    final response = await ApiClient.postJson(
      '/chat/$roomId/messages',
      body: {'content': message},
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final extractedMessage = _extractMessage(
        response,
        fallbackPrefix: 'Gagal mengirim pesan',
      );

      if (_shouldReactivateRoom(extractedMessage)) {
        await reactivateRoom(roomId);
        final retryResponse = await ApiClient.postJson(
          '/chat/$roomId/messages',
          body: {'content': message},
          authorized: true,
        );

        if (retryResponse.statusCode < 200 || retryResponse.statusCode >= 300) {
          throw AuthServiceException(
            _extractMessage(
              retryResponse,
              fallbackPrefix: 'Gagal mengirim pesan',
            ),
          );
        }

        invalidateSessionCache();

        final retryDecoded =
            retryResponse.body.isEmpty ? null : jsonDecode(retryResponse.body);
        final retryParsed = _parseMessageFromAny(retryDecoded);
        if (retryParsed != null) {
          return retryParsed;
        }

        return ChatMessageData(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          roomId: roomId,
          text: message,
          senderRole: _currentRole(),
          senderAccountId: '',
          timestampLabel: _timeLabel(DateTime.now()),
          createdAt: DateTime.now(),
          roomStatus: '',
          clientMessageId: '',
        );
      }

      throw AuthServiceException(extractedMessage);
    }

    invalidateSessionCache();

    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final parsed = _parseMessageFromAny(decoded);
    if (parsed != null) {
      return parsed;
    }

    return ChatMessageData(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      roomId: roomId,
      text: message,
      senderRole: _currentRole(),
      senderAccountId: '',
      timestampLabel: _timeLabel(DateTime.now()),
      createdAt: DateTime.now(),
      roomStatus: '',
      clientMessageId: '',
    );
    */
  }

  /// After a chat ended: a new paid chat with the same talent, in a new
  /// room. Returns that room (or a chat with them that is still open).
  static Future<ChatSessionSummary> reactivateRoom(
    String roomId, {
    int durationMinutes = 60,
    int? expectedCoinAmount,
  }) async {
    final response = await ApiClient.postJson(
      '/chat/$roomId/reactivate',
      body: <String, dynamic>{
        'duration_minutes': durationMinutes,
        'expected_coin_amount': ?expectedCoinAmount,
      },
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr(
            'Failed to reactivate the chat room',
            'Gagal mengaktifkan ulang ruang obrolan',
          ),
        ),
      );
    }

    invalidateSessionCache();
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final session = _parseSessionFromAny(decoded);
    if (session == null || session.roomId.isEmpty) {
      throw AuthServiceException(
        tr(
          'The new chat was created, but its data was not found.',
          'Obrolan baru sudah dibuat, tetapi datanya tidak ditemukan.',
        ),
      );
    }
    return session;
  }

  /// User: ends a running paid chat now (the talent is paid in full), or
  /// cancels an order the talent has not opened yet (coins come back).
  static Future<void> finishChat(String roomId) async {
    final response = await ApiClient.postJson(
      '/chat/$roomId/finish',
      body: const <String, dynamic>{},
      authorized: true,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr(
            'Failed to end the chat',
            'Gagal mengakhiri obrolan',
          ),
        ),
      );
    }
    invalidateSessionCache();
    await refreshRoom(roomId);
  }

  /// Reads the room again for this account (permissions, timers, requests)
  /// and updates its clock.
  static Future<void> refreshRoom(String roomId) async {
    try {
      final decoded = await ApiClient.getJson(
        '/meet-requests/$roomId',
        useCache: false,
        forceRefresh: true,
      );
      final room = decoded is Map ? decoded['data'] : null;
      final clock = ChatRoomClock.fromRoom(room, receivedAt: DateTime.now());
      if (clock != null) {
        final notifier = roomClock(roomId);
        notifier.value = clock.settle(notifier.value);
      }
    } catch (_) {
      // The next load of the messages refreshes it again.
    }
  }

  static void invalidateSessionCache() {
    ApiClient.invalidateCache('/chat-sessions');
  }

  static List<ChatSessionSummary> _parseSessionList(dynamic decoded) {
    final candidates = <dynamic>[];
    if (decoded is Map<String, dynamic>) {
      candidates.addAll([
        decoded['data'],
        decoded['items'],
        decoded['results'],
        decoded,
      ]);
    } else {
      candidates.add(decoded);
    }

    for (final candidate in candidates) {
      if (candidate is List) {
        return candidate
            .map(_parseSessionFromAny)
            .whereType<ChatSessionSummary>()
            .toList(growable: false);
      }
    }

    final singleSession = _parseSessionFromAny(decoded);
    if (singleSession != null) {
      return [singleSession];
    }

    return const [];
  }

  static ChatSessionSummary? _parseSessionFromAny(dynamic value) {
    if (value is Map<String, dynamic>) {
      final roomId = _firstNonEmpty([
        value['room_id'],
        value['session_id'],
        value['chat_room_id'],
        _nestedValue(value['room'], 'room_id'),
        _nestedValue(value['room'], 'id'),
        value['id'],
      ]);
      if (roomId.isEmpty) {
        final nested = value['data'];
        if (nested != null && nested != value) {
          return _parseSessionFromAny(nested);
        }
        return null;
      }

      final participant = _resolveCounterpartParticipant(value);

      final channelType = _normalizeChannelType(
        _firstNonEmpty([
          value['channel_type'],
          value['type'],
        ], fallback: 'chat'),
      );

      return ChatSessionSummary(
        roomId: roomId,
        counterpartName: participant?.name ?? tr('User', 'Pengguna'),
        counterpartAvatarUrl: participant?.avatarUrl ?? '',
        counterpartAccountId: participant?.accountId ?? '',
        counterpartCountry: participant?.country ?? _countryNameFromAny(value),
        counterpartCountryCode:
            participant?.countryCode ?? _countryCodeFromAny(value),
        counterpartRole: participant?.role ?? '',
        channelType: channelType,
        lastMessageText: _firstNonEmpty([
          _nestedValue(value['last_message'], 'message'),
          _nestedValue(value['last_message'], 'text'),
          _nestedValue(value['last_message'], 'content'),
          value['last_message'],
        ]),
        lastMessageTimeLabel: _timeLabel(
          _dateTimeFromAny(
            _firstNonEmpty([
              _nestedValue(value['last_message'], 'created_at'),
              value['updated_at'],
              value['created_at'],
            ]),
          ),
        ),
        isActiveNow: _sessionIsActiveNow(value),
        status: _firstNonEmpty([
          value['status'],
          if (_boolValue(value['is_active'])) 'active',
        ], fallback: 'active'),
        unreadCount: _intValue(value['unread_count']),
        isMeetChat: _firstNonEmpty([value['meet_booking_id']]).isNotEmpty,
      );
    }
    return null;
  }

  static Future<ChatSessionSummary?> _findExistingChatSession({
    required String counterpartAccountId,
  }) async {
    final trimmedCounterpartAccountId = counterpartAccountId.trim();
    if (trimmedCounterpartAccountId.isEmpty) {
      return null;
    }

    final sessions = await getChatSessions(forceRefresh: true);
    for (final session in sessions) {
      if (session.channelType != 'chat') {
        continue;
      }

      if (session.counterpartAccountId == trimmedCounterpartAccountId) {
        return session;
      }
    }

    return null;
  }

  static Future<ChatSessionSummary?> _findReusableChatSession({
    required String talentAccountId,
  }) async {
    final trimmedTalentAccountId = talentAccountId.trim();
    if (trimmedTalentAccountId.isEmpty) {
      return null;
    }

    final decoded = await ApiClient.getJson(
      '/chat-sessions',
      useCache: true,
      forceRefresh: true,
      maxAge: _sessionCacheMaxAge,
    );

    for (final sessionMap in _extractSessionMaps(decoded)) {
      if (!_hasReusableChatStatus(sessionMap)) {
        continue;
      }

      if (_sessionTalentAccountId(sessionMap) != trimmedTalentAccountId) {
        continue;
      }

      final parsedSession = _parseSessionFromAny(sessionMap);
      if (parsedSession != null) {
        return parsedSession;
      }
    }

    return null;
  }

  static Iterable<Map<String, dynamic>> _extractSessionMaps(
    dynamic value,
  ) sync* {
    if (value is List) {
      for (final item in value) {
        yield* _extractSessionMaps(item);
      }
      return;
    }

    if (value is! Map<String, dynamic>) {
      return;
    }

    final nestedCollections = [value['data'], value['items'], value['results']];

    var yieldedNested = false;
    for (final nested in nestedCollections) {
      if (nested is List || nested is Map<String, dynamic>) {
        yieldedNested = true;
        yield* _extractSessionMaps(nested);
      }
    }

    if (!yieldedNested) {
      yield value;
    }
  }

  /// Like calls: a chat is continued while it runs or still waits for the
  /// talent's first reply. A "confirmed" chat whose hour is over stays
  /// "confirmed" on the server, so the time decides, not the status.
  @visibleForTesting
  static ChatMessageData? parseMessageForTest(dynamic value) =>
      _parseMessageFromAny(value);

  @visibleForTesting
  static bool hasReusableChatStatus(Map<String, dynamic> session) =>
      _hasReusableChatStatus(session);

  static bool _hasReusableChatStatus(Map<String, dynamic> session) {
    final normalizedStatus = _firstNonEmpty([
      session['status'],
      _nestedValue(session['room'], 'status'),
    ]).trim().toLowerCase();

    if (normalizedStatus == 'pending') {
      return true;
    }
    return _sessionIsActiveNow(session);
  }

  static String _sessionTalentAccountId(Map<String, dynamic> session) {
    return _firstNonEmpty([
      _nestedValue(session['talent'], 'account_id'),
      session['talent_account_id'],
      _nestedValue(session['room'], 'talent_account_id'),
      session['counterpart_role'] == 'talent'
          ? session['counterpart_account_id']
          : '',
      _currentRole() == 'user'
          ? _resolveCounterpartParticipant(session)?.accountId
          : '',
    ]);
  }

  static List<ChatMessageData> _parseMessageList(dynamic decoded) {
    final candidates = <dynamic>[];
    if (decoded is Map<String, dynamic>) {
      candidates.addAll([
        decoded['data'],
        decoded['items'],
        decoded['messages'],
        decoded['results'],
        decoded,
      ]);
    } else {
      candidates.add(decoded);
    }

    for (final candidate in candidates) {
      if (candidate is List) {
        return candidate
            .map(_parseMessageFromAny)
            .whereType<ChatMessageData>()
            .toList(growable: false);
      }
    }

    final singleMessage = _parseMessageFromAny(decoded);
    if (singleMessage != null) {
      return [singleMessage];
    }

    return const [];
  }

  static ChatMessageData? _parseMessageFromAny(dynamic value) {
    if (value is Map<String, dynamic>) {
      final nested = value['data'];
      if (nested != null && nested != value) {
        final nestedMessage = _parseMessageFromAny(nested);
        if (nestedMessage != null) {
          return nestedMessage;
        }
      }

      final text = _firstNonEmpty([
        value['content'],
        value['text'],
        value['body'],
        value['message'],
      ]);
      if (text.isEmpty) {
        return null;
      }

      final createdAt = _dateTimeFromAny(
        _firstNonEmpty([
          value['created_at'],
          value['sent_at'],
          value['timestamp'],
        ]),
      );

      return ChatMessageData(
        id: _firstNonEmpty([
          value['id'],
          value['message_id'],
          createdAt.millisecondsSinceEpoch.toString(),
        ]),
        roomId: _firstNonEmpty([value['room_id'], value['chat_room_id']]),
        text: text,
        senderRole: _normalizeSenderRole(
          _firstNonEmpty([
            value['sender_role'],
            _nestedValue(value['sender'], 'role'),
            value['role'],
            _nestedValue(value['sender'], 'type'),
          ], fallback: 'user'),
        ),
        senderAccountId: _firstNonEmpty([
          value['sender_account_id'],
          _nestedValue(value['sender'], 'account_id'),
          value['account_id'],
        ]),
        timestampLabel: _timeLabel(createdAt),
        createdAt: createdAt,
        roomStatus: _firstNonEmpty([
          value['room_status'],
          _nestedValue(value['room'], 'status'),
        ]),
        clientMessageId: _firstNonEmpty([value['client_message_id']]),
        messageType: _firstNonEmpty([value['message_type']], fallback: 'text'),
        media: ChatMedia.tryParse(value['media']),
        caption: value['caption']?.toString().trim() ?? '',
        replyTo: ChatReplyPreview.tryParse(value['reply_to']),
      );
    }
    return null;
  }

  static bool _shouldReactivateRoom(String message) {
    final normalized = message.trim().toLowerCase();
    return normalized.contains('chat_session_closed') ||
        normalized.contains('not active at this time') ||
        normalized.contains('session closed');
  }

  static bool _sessionIsActiveNow(Map<String, dynamic> value) {
    if (value.containsKey('is_active_now')) {
      return _boolValue(value['is_active_now']);
    }
    final nestedRoomIsActiveNow = _nestedValue(value['room'], 'is_active_now');
    if (nestedRoomIsActiveNow != null) {
      return _boolValue(nestedRoomIsActiveNow);
    }

    final normalizedStatus = _firstNonEmpty([
      value['status'],
      _nestedValue(value['room'], 'status'),
      if (_boolValue(value['is_active'])) 'active',
    ]).trim().toLowerCase();
    return normalizedStatus == 'active' ||
        normalizedStatus == 'pending' ||
        normalizedStatus == 'confirmed';
  }

  static _ChatParticipant? _participantFromAny(dynamic value) {
    if (value is Map<String, dynamic>) {
      return _ChatParticipant(
        name: _firstNonEmpty([
          value['stage_name'],
          value['call_name'],
          value['name'],
          value['display_name'],
          [
            _stringValue(value['first_name']),
            _stringValue(value['last_name']),
          ].where((item) => item.isNotEmpty).join(' '),
        ], fallback: tr('User', 'Pengguna')),
        avatarUrl: ApiConfig.resolveExternalUrl(
          _firstNonEmpty([
            value['avatar_url'],
            value['image_url'],
            _nestedValue(value['talent_information'], 'avatar_url'),
            _nestedValue(value['profile_summary'], 'avatar_url'),
          ]),
        ),
        accountId: _firstNonEmpty([value['account_id'], value['id']]),
        country: _countryNameFromAny(value),
        role: _firstNonEmpty([value['role'], value['type']]),
        countryCode: _countryCodeFromAny(value),
      );
    }
    return null;
  }

  static String _countryNameFromAny(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return '';
    }

    return _firstNonEmpty([
      value['country'],
      value['nationality'],
      _nestedValue(value['account'], 'country'),
      _nestedValue(value['talent_information'], 'country'),
      _nestedValue(value['profile_summary'], 'country'),
    ]);
  }

  static String _countryCodeFromAny(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return '';
    }

    return countryCodeFor(
      code: _firstNonEmpty([
        value['country_code'],
        value['countryCode'],
        value['nationality_code'],
        _nestedValue(value['account'], 'country_code'),
        _nestedValue(value['talent_information'], 'country_code'),
        _nestedValue(value['profile_summary'], 'country_code'),
      ]),
      country: _countryNameFromAny(value),
      phoneCode: _firstNonEmpty([
        value['phone_country_code'],
        _nestedValue(value['account'], 'phone_country_code'),
      ]),
    );
  }

  static _ChatParticipant? _resolveCounterpartParticipant(
    Map<String, dynamic> session,
  ) {
    final role = _currentRole();
    final directParticipant =
        _participantFromAny(session['counterpart']) ??
        _participantFromAny(session['participant']) ??
        _participantFromAny(session['peer']);
    if (directParticipant != null) {
      return directParticipant;
    }

    final roleSpecificParticipant = role == 'talent'
        ? _participantFromAny(session['user'])
        : _participantFromAny(session['talent']);
    if (roleSpecificParticipant != null) {
      return roleSpecificParticipant;
    }

    final fallbackParticipant = role == 'talent'
        ? _participantFromAny({
            'name': _firstNonEmpty([
              session['user_call_name'],
              session['user_name'],
              session['customer_name'],
            ]),
            'avatar_url': _firstNonEmpty([
              session['user_avatar_url'],
              session['customer_avatar_url'],
            ]),
            'account_id': _firstNonEmpty([
              session['user_account_id'],
              session['customer_account_id'],
            ]),
            'country': _firstNonEmpty([
              session['user_country'],
              session['customer_country'],
            ]),
            'country_code': _firstNonEmpty([
              session['user_country_code'],
              session['customer_country_code'],
            ]),
            'phone_country_code': _firstNonEmpty([
              session['user_phone_country_code'],
              session['customer_phone_country_code'],
            ]),
            'role': 'user',
          })
        : _participantFromAny({
            'stage_name': _firstNonEmpty([
              session['talent_stage_name'],
              session['talent_name'],
            ]),
            'avatar_url': _firstNonEmpty([
              session['talent_avatar_url'],
              session['avatar_url'],
            ]),
            'account_id': _firstNonEmpty([
              session['talent_account_id'],
              session['account_id'],
            ]),
            'role': 'talent',
          });

    if (fallbackParticipant != null &&
        (fallbackParticipant.accountId.isNotEmpty ||
            fallbackParticipant.name != tr('User', 'Pengguna'))) {
      return fallbackParticipant;
    }

    return _participantFromAny(session['user']) ??
        _participantFromAny(session['talent']);
  }

  static dynamic _nestedValue(dynamic parent, String key) {
    if (parent is Map<String, dynamic>) {
      return parent[key];
    }
    return null;
  }

  static String _normalizeChannelType(String value) {
    final normalized = value.trim().toLowerCase();
    switch (normalized) {
      case 'telephone':
      case 'voice_call':
      case 'call':
      case 'voice':
        return 'voice';
      case 'video_call':
      case 'video':
        return 'video';
      case 'meet':
      case 'offline_meet':
        return 'meet';
      default:
        return 'chat';
    }
  }

  static String _normalizeSenderRole(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'talent' ||
        normalized == 'host' ||
        normalized == 'creator' ||
        normalized == 'streamer') {
      return 'talent';
    }
    if (normalized == 'user' ||
        normalized == 'customer' ||
        normalized == 'member' ||
        normalized == 'client') {
      return 'user';
    }

    if (_currentRole() == 'talent' &&
        (normalized.contains('talent') || normalized.contains('host'))) {
      return 'talent';
    }

    return 'user';
  }

  static bool isMessageFromCurrentActor(
    ChatMessageData message, {
    required String counterpartAccountId,
  }) {
    final senderAccountId = message.senderAccountId.trim();
    final currentAccountId = AuthSession.instance.accountId.trim();
    if (senderAccountId.isNotEmpty && currentAccountId.isNotEmpty) {
      return senderAccountId == currentAccountId;
    }

    final trimmedCounterpartAccountId = counterpartAccountId.trim();
    if (senderAccountId.isNotEmpty && trimmedCounterpartAccountId.isNotEmpty) {
      return senderAccountId != trimmedCounterpartAccountId;
    }

    final normalizedRole = _normalizeSenderRole(message.senderRole);
    return normalizedRole == _currentRole();
  }

  static String _currentRole() {
    final role = AuthSession.instance.role?.trim().toLowerCase();
    return role == 'talent' ? 'talent' : 'user';
  }

  static DateTime _dateTimeFromAny(String value) {
    if (value.isEmpty) {
      return DateTime.now();
    }
    return DateTime.tryParse(value)?.toLocal() ?? DateTime.now();
  }

  static String _timeLabel(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static bool _boolValue(dynamic value) {
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value != 0;
    }
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      return normalized == 'true' || normalized == '1';
    }
    return false;
  }

  static int _intValue(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value.trim()) ?? 0;
    }
    return 0;
  }

  static String _stringValue(dynamic value) {
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return '';
  }

  static String _firstNonEmpty(List<dynamic> values, {String fallback = ''}) {
    for (final value in values) {
      final normalized = _stringValue(value);
      if (normalized.isNotEmpty) {
        return normalized;
      }
    }
    return fallback;
  }

  static String _extractMessage(
    dynamic response, {
    required String fallbackPrefix,
  }) {
    if (response.body is String) {
      throwIfNotEnoughCoins(response.body as String);
    }
    try {
      if (response.body is String && (response.body as String).isNotEmpty) {
        final decoded = jsonDecode(response.body as String);
        if (decoded is Map<String, dynamic>) {
          final messageCandidates = [
            decoded['message'],
            decoded['error'],
            _nestedValue(decoded['data'], 'message'),
            _nestedValue(decoded['data'], 'code'),
            _nestedValue(decoded['data'], 'error'),
          ];

          for (final candidate in messageCandidates) {
            if (candidate is String && candidate.trim().isNotEmpty) {
              return candidate.trim();
            }
          }
        }
      }
    } catch (_) {}

    final statusCode = response.statusCode;
    return tr(
      '$fallbackPrefix. The server returned status $statusCode.',
      '$fallbackPrefix. Server mengembalikan status $statusCode.',
    );
  }
}

class ChatRealtimeClient {
  ChatRealtimeClient._();

  static final ChatRealtimeClient instance = ChatRealtimeClient._();

  io.Socket? _chatSocket;
  io.Socket? _notificationSocket;
  String _chatSocketToken = '';
  String _notificationSocketToken = '';
  final StreamController<ChatMessageData> _messageController =
      StreamController<ChatMessageData>.broadcast();
  final StreamController<ChatReadReceiptData> _readReceiptController =
      StreamController<ChatReadReceiptData>.broadcast();
  final StreamController<void> _sessionController =
      StreamController<void>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<Map<String, dynamic>> _notificationActivityController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<TalentPresenceChange> _talentPresenceController =
      StreamController<TalentPresenceChange>.broadcast();
  final Map<String, _PendingOutgoingMessage> _pendingOutgoingMessages =
      <String, _PendingOutgoingMessage>{};
  final Set<String> _joinedRooms = <String>{};
  bool _notificationsSubscribed = false;

  void _logSocketEvent(String event, [Object? payload]) {
    final role = AuthSession.instance.role?.trim().toLowerCase() ?? 'unknown';
    final accountId = AuthSession.instance.accountId.trim();
    final suffix = payload == null
        ? ''
        : ' payload=${_stringifyPayload(payload)}';
    final message = '[chat-socket][$role][$accountId] $event$suffix';
    developer.log(message, name: 'ChatRealtimeClient');
    print(message);
  }

  String _stringifyPayload(Object payload) {
    try {
      return jsonEncode(payload);
    } catch (_) {
      return payload.toString();
    }
  }

  Stream<ChatMessageData> get messageStream => _messageController.stream;
  Stream<ChatReadReceiptData> get readReceiptStream =>
      _readReceiptController.stream;
  Stream<void> get sessionStream => _sessionController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<Map<String, dynamic>> get notificationActivityStream =>
      _notificationActivityController.stream;

  /// A talent switched online or offline. Sent to every signed-in app.
  Stream<TalentPresenceChange> get talentPresenceStream =>
      _talentPresenceController.stream;
  bool get isConnected => _chatSocket?.connected ?? false;

  Future<void> connect() async {
    await _connectChat();
    unawaited(
      _connectNotifications().catchError((Object error, StackTrace stackTrace) {
        _errorController.add(
          tr(
            'Notification connection failed: $error',
            'Koneksi notifikasi gagal: $error',
          ),
        );
      }),
    );
  }

  Future<void> _connectChat() async {
    final token = AuthSession.instance.accessToken ?? '';
    final socketUrl = '${ApiConfig.socketBaseUrl}/chat';

    if (_chatSocket != null && _chatSocketToken != token) {
      _chatSocket?.dispose();
      _chatSocket = null;
      _chatSocketToken = '';
    }

    if (_chatSocket != null) {
      await _waitForSocketConnection(
        _chatSocket!,
        label: 'chat',
        url: socketUrl,
      );
      return;
    }

    final socket = io.io(
      socketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableReconnection()
          .disableAutoConnect()
          .setExtraHeaders(
            token.isNotEmpty ? {'Authorization': 'Bearer $token'} : {},
          )
          .setAuth(token.isNotEmpty ? {'token': token} : {})
          .build(),
    );

    _chatSocket = socket;
    _chatSocketToken = token;
    _bindChatEvents(socket);
    await _waitForSocketConnection(socket, label: 'chat', url: socketUrl);
  }

  Future<void> _connectNotifications() async {
    final token = AuthSession.instance.accessToken ?? '';
    final socketUrl = '${ApiConfig.socketBaseUrl}/notifications';

    if (_notificationSocket != null && _notificationSocketToken != token) {
      _notificationSocket?.dispose();
      _notificationSocket = null;
      _notificationSocketToken = '';
    }

    if (_notificationSocket != null) {
      await _waitForSocketConnection(
        _notificationSocket!,
        label: 'notifications',
        url: socketUrl,
      );
      return;
    }

    final socket = io.io(
      socketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableReconnection()
          .disableAutoConnect()
          .setExtraHeaders(
            token.isNotEmpty ? {'Authorization': 'Bearer $token'} : {},
          )
          .setAuth(token.isNotEmpty ? {'token': token} : {})
          .build(),
    );

    _notificationSocket = socket;
    _notificationSocketToken = token;
    _bindNotificationEvents(socket);
    await _waitForSocketConnection(
      socket,
      label: 'notifications',
      url: socketUrl,
    );
  }

  void disconnect() {
    for (final pending in _pendingOutgoingMessages.values) {
      pending.timeout.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(
          AuthServiceException(
            tr(
              'The realtime chat connection was closed.',
              'Koneksi waktu nyata obrolan ditutup.',
            ),
          ),
        );
      }
    }
    _pendingOutgoingMessages.clear();
    _joinedRooms.clear();
    _notificationsSubscribed = false;
    _chatSocket?.dispose();
    _notificationSocket?.dispose();
    _chatSocket = null;
    _notificationSocket = null;
    _chatSocketToken = '';
    _notificationSocketToken = '';
  }

  Future<void> ensureRoomSubscription(String roomId) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      return;
    }

    await connect();
    final isNewRoom = _joinedRooms.add(trimmedRoomId);
    if (!isNewRoom && !isConnected) {
      return;
    }

    _emitJoinRoom(trimmedRoomId);
  }

  Future<void> markRoomRead(String roomId) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      return;
    }

    await connect();
    _subscribeNotifications();
    final socket = _notificationSocket;
    if (socket == null || !socket.connected) {
      throw AuthServiceException(
        tr(
          'The notification connection is not ready.',
          'Koneksi notifikasi belum siap.',
        ),
      );
    }

    final completer = Completer<void>();
    socket.emitWithAck(
      'mark_room_read',
      {'room_id': trimmedRoomId},
      ack: (dynamic ack) {
        final ackError = _parseAckError(ack);
        if (ackError.isNotEmpty) {
          if (!completer.isCompleted) {
            completer.completeError(AuthServiceException(ackError));
          }
          return;
        }

        if (!completer.isCompleted) {
          completer.complete();
        }
      },
    );

    await completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => throw AuthServiceException(
        tr(
          'The server did not acknowledge mark_room_read.',
          'Server tidak mengirim konfirmasi mark_room_read.',
        ),
      ),
    );

    ChatService.invalidateSessionCache();
    _sessionController.add(null);
  }

  Future<ChatMessageData> sendMessage(
    String roomId,
    String content, {
    String? clientMessageId,
    String? replyToMessageId,
  }) async {
    await ensureRoomSubscription(roomId);
    final trimmedContent = content.trim();
    if (trimmedContent.isEmpty) {
      throw AuthServiceException(
        tr('Message content must not be empty', 'Isi pesan tidak boleh kosong'),
      );
    }

    if (!isConnected) {
      throw AuthServiceException(
        tr(
          'The realtime chat connection is not ready.',
          'Koneksi waktu nyata obrolan belum siap.',
        ),
      );
    }

    final resolvedClientMessageId = clientMessageId?.trim().isNotEmpty == true
        ? clientMessageId!.trim()
        : 'local-${DateTime.now().microsecondsSinceEpoch}';
    final payload = {
      'room_id': roomId,
      'content': trimmedContent,
      'message_type': 'text',
      'client_message_id': resolvedClientMessageId,
      'reply_to_message_id': ?replyToMessageId,
    };
    _logSocketEvent('emit send_message', payload);

    final ackCompleter = Completer<ChatMessageData>();
    final ackTimeout = Timer(const Duration(seconds: 6), () {
      final pending = _pendingOutgoingMessages.remove(resolvedClientMessageId);
      if (pending != null) {
        pending.timeout.cancel();
      }
      if (!ackCompleter.isCompleted) {
        ackCompleter.completeError(
          AuthServiceException(
            tr(
              'The server did not acknowledge or echo chat_message to the sender.',
              'Server tidak mengirim konfirmasi atau echo chat_message ke pengirim.',
            ),
          ),
        );
      }
    });
    _pendingOutgoingMessages[resolvedClientMessageId] = _PendingOutgoingMessage(
      clientMessageId: resolvedClientMessageId,
      roomId: roomId,
      content: trimmedContent,
      senderRole: ChatService._currentRole(),
      senderAccountId: AuthSession.instance.accountId.trim(),
      createdAt: DateTime.now(),
      completer: ackCompleter,
      timeout: ackTimeout,
    );

    _chatSocket?.emitWithAck(
      'send_message',
      payload,
      ack: (dynamic ack) {
        _logSocketEvent('ack send_message', ack);
        if (ackCompleter.isCompleted) {
          return;
        }

        final parsedAck = _parseAckMessage(ack);
        if (parsedAck != null) {
          _completePendingOutgoingMessage(resolvedClientMessageId, parsedAck);
          return;
        }

        final ackError = _parseAckError(ack);
        if (ackError.isNotEmpty) {
          _failPendingOutgoingMessage(
            resolvedClientMessageId,
            AuthServiceException(ackError),
          );
          return;
        }
      },
    );

    try {
      return await ackCompleter.future;
    } finally {
      final pending = _pendingOutgoingMessages.remove(resolvedClientMessageId);
      pending?.timeout.cancel();
    }
  }

  void _emitJoinRoom(String roomId) {
    if (!isConnected) {
      return;
    }

    final payload = {'room_id': roomId};
    _logSocketEvent('emit join_room', payload);
    _chatSocket?.emitWithAck(
      'join_room',
      payload,
      ack: (dynamic ack) {
        _logSocketEvent('ack join_room', ack);
        final ackError = _parseAckError(ack);
        if (ackError.isNotEmpty) {
          _errorController.add(ackError);
          _sessionController.add(null);
        }
      },
    );
  }

  Future<void> _waitForSocketConnection(
    io.Socket socket, {
    required String label,
    required String url,
  }) async {
    if (socket.connected) {
      return;
    }

    final completer = Completer<void>();

    void handleConnect(dynamic _) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    void handleError(dynamic error) {
      if (!completer.isCompleted) {
        final detail = error == null ? 'unknown error' : error.toString();
        completer.completeError(
          AuthServiceException(
            tr(
              'Realtime $label connection to $url failed: $detail',
              'Koneksi waktu nyata $label gagal ke $url: $detail',
            ),
          ),
        );
      }
    }

    socket.on('connect', handleConnect);
    socket.on('connect_error', handleError);
    socket.on('error', handleError);
    socket.connect();

    try {
      await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => throw AuthServiceException(
          tr(
            'Realtime $label connection to $url timed out.',
            'Koneksi waktu nyata $label waktu habis ke $url.',
          ),
        ),
      );
    } finally {
      socket.off('connect', handleConnect);
      socket.off('connect_error', handleError);
      socket.off('error', handleError);
    }
  }

  void _bindChatEvents(io.Socket socket) {
    socket.onConnect((_) {
      _logSocketEvent('connect chat');
      for (final roomId in _joinedRooms) {
        _emitJoinRoom(roomId);
      }
      _sessionController.add(null);
    });

    socket.on('connect_error', (dynamic payload) {
      _logSocketEvent('connect_error chat', payload ?? '');
      final message = payload?.toString().trim();
      if (message != null && message.isNotEmpty) {
        _errorController.add(message);
      }
    });

    socket.on('chat_error', (dynamic payload) {
      _logSocketEvent('event chat_error', payload ?? '');
      final message = _parseAckError(payload);
      if (message.isNotEmpty) {
        _errorController.add(message);
      }
    });

    void handleMessage(dynamic payload) {
      _logSocketEvent('event chat_message raw', payload ?? '');
      final parsed = ChatService._parseMessageFromAny(payload);
      if (parsed != null) {
        final resolvedMessage = _resolvePendingOutgoingMessage(parsed);
        _logSocketEvent('event chat_message parsed', {
          'id': resolvedMessage.id,
          'room_id': resolvedMessage.roomId,
          'sender_role': resolvedMessage.senderRole,
          'sender_account_id': resolvedMessage.senderAccountId,
          'client_message_id': resolvedMessage.clientMessageId,
          'text': resolvedMessage.text,
        });
        _messageController.add(resolvedMessage);
        _sessionController.add(null);
      }
    }

    void handleSession(dynamic payload) {
      _logSocketEvent('event room_joined', payload ?? '');
      _sessionController.add(null);
      final parsedMessage = ChatService._parseMessageFromAny(payload);
      if (parsedMessage != null) {
        _messageController.add(parsedMessage);
      }
    }

    void handleReadReceipt(dynamic payload) {
      final parsed = _parseReadReceiptFromAny(payload);
      if (parsed != null) {
        ChatService.updateTicks(parsed.roomId, readAt: parsed.readAt);
        _readReceiptController.add(parsed);
      }
    }

    // The other side's phone received the messages: two grey ticks.
    socket.on('message_delivered', (dynamic payload) {
      if (payload is Map) {
        ChatService.updateTicks(
          payload['room_id']?.toString() ?? '',
          deliveredAt: ChatService._optionalDate(payload['delivered_at']),
        );
      }
    });

    for (final event in const ['chat_message']) {
      socket.on(event, handleMessage);
    }

    for (final event in const ['message_read']) {
      socket.on(event, handleReadReceipt);
    }

    for (final event in const ['room_joined']) {
      socket.on(event, handleSession);
    }

    // A paid chat started, ended, or got a request for more time.
    socket.on('chat_session_updated', (dynamic payload) {
      final room = payload is Map ? payload['room'] : null;
      final roomId = room is Map ? room['id']?.toString() ?? '' : '';
      if (roomId.isNotEmpty) {
        unawaited(
          ChatService.refreshRoom(roomId).then((_) {
            _sessionController.add(null);
          }),
        );
      }
    });
  }

  ChatMessageData _resolvePendingOutgoingMessage(ChatMessageData message) {
    if (message.clientMessageId.isNotEmpty) {
      _logSocketEvent('resolve pending by client_message_id', {
        'client_message_id': message.clientMessageId,
        'sender_role': message.senderRole,
        'sender_account_id': message.senderAccountId,
      });
      return _completePendingOutgoingMessage(message.clientMessageId, message);
    }

    final now = DateTime.now();
    for (final pending in _pendingOutgoingMessages.values) {
      final isSameRoom = pending.roomId == message.roomId;
      final isSameSenderRole = pending.senderRole == message.senderRole;
      final isSameContent = pending.content == message.text.trim();
      final isRecent =
          now.difference(pending.createdAt) <= const Duration(seconds: 10);
      if (isSameRoom && isSameSenderRole && isSameContent && isRecent) {
        _logSocketEvent('resolve pending by heuristic', {
          'pending_client_message_id': pending.clientMessageId,
          'sender_role': message.senderRole,
          'sender_account_id': message.senderAccountId,
          'text': message.text,
        });
        return _completePendingOutgoingMessage(
          pending.clientMessageId,
          message,
        );
      }
    }

    return message;
  }

  ChatMessageData _completePendingOutgoingMessage(
    String clientMessageId,
    ChatMessageData message,
  ) {
    final pending = _pendingOutgoingMessages.remove(clientMessageId);
    if (pending == null) {
      _logSocketEvent('complete pending miss', {
        'client_message_id': clientMessageId,
        'sender_role': message.senderRole,
        'sender_account_id': message.senderAccountId,
      });
      return message;
    }

    final resolvedMessage = ChatMessageData(
      id: message.id,
      roomId: message.roomId,
      text: message.text,
      senderRole: pending.senderRole,
      senderAccountId: message.senderAccountId.trim().isNotEmpty
          ? message.senderAccountId
          : pending.senderAccountId,
      timestampLabel: message.timestampLabel,
      createdAt: message.createdAt,
      roomStatus: message.roomStatus,
      clientMessageId: message.clientMessageId,
      messageType: message.messageType,
      media: message.media,
      caption: message.caption,
      replyTo: message.replyTo,
    );

    pending.timeout.cancel();
    if (!pending.completer.isCompleted) {
      pending.completer.complete(resolvedMessage);
    }

    _logSocketEvent('complete pending hit', {
      'client_message_id': clientMessageId,
      'resolved_sender_role': resolvedMessage.senderRole,
      'resolved_sender_account_id': resolvedMessage.senderAccountId,
      'text': resolvedMessage.text,
    });

    return resolvedMessage;
  }

  void _failPendingOutgoingMessage(String clientMessageId, Object error) {
    final pending = _pendingOutgoingMessages.remove(clientMessageId);
    if (pending == null) {
      return;
    }

    pending.timeout.cancel();
    if (!pending.completer.isCompleted) {
      pending.completer.completeError(error);
    }
  }

  void _bindNotificationEvents(io.Socket socket) {
    socket.onConnect((_) {
      _subscribeNotifications();
      _sessionController.add(null);
    });

    socket.on('connect_error', (dynamic payload) {
      final message = payload?.toString().trim();
      if (message != null && message.isNotEmpty) {
        _errorController.add(message);
      }
    });

    socket.on('notification_activity', (dynamic payload) {
      final activity = payload is Map<String, dynamic>
          ? payload
          : payload is Map
          ? Map<String, dynamic>.from(payload)
          : null;
      // A balance change is not a chat event: no session list reload.
      if (activity?['type'] != 'wallet_updated') {
        _sessionController.add(null);
      }
      if (activity != null) {
        _notificationActivityController.add(activity);
      }
    });

    socket.on('notification_unread_summary', (_) {
      _sessionController.add(null);
    });

    socket.on('talent_presence_changed', (dynamic payload) {
      final change = TalentPresenceChange.tryParse(payload);
      if (change != null) {
        _talentPresenceController.add(change);
      }
    });
  }

  void _subscribeNotifications() {
    if (_notificationsSubscribed ||
        !(_notificationSocket?.connected ?? false)) {
      return;
    }

    _notificationSocket?.emitWithAck('subscribe_notifications', const {
      'scope': 'chat',
    }, ack: (_) {});
    _notificationsSubscribed = true;
  }

  ChatMessageData? _parseAckMessage(dynamic ack) {
    if (ack is! Map<String, dynamic>) {
      return null;
    }

    final success = ack['success'];
    if (success is bool && !success) {
      return null;
    }

    return ChatService._parseMessageFromAny(ack['data'] ?? ack);
  }

  String _parseAckError(dynamic ack) {
    if (ack is Map<String, dynamic>) {
      final success = ack['success'];
      if (success is bool && success) {
        return '';
      }

      final message = ChatService._firstNonEmpty([
        ChatService._nestedValue(ack['data'], 'message'),
        ChatService._nestedValue(ack['data'], 'code'),
        ack['message'],
        ack['error'],
      ]);
      return message;
    }

    if (ack is String && ack.trim().isNotEmpty) {
      return ack.trim();
    }

    return '';
  }

  ChatReadReceiptData? _parseReadReceiptFromAny(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }

    final source = value['data'] is Map<String, dynamic>
        ? value['data'] as Map<String, dynamic>
        : value;
    final roomId = ChatService._firstNonEmpty([source['room_id']]);
    final lastReadMessageId = ChatService._firstNonEmpty([
      source['last_read_message_id'],
    ]);
    final rawReadAt = ChatService._stringValue(source['read_at']);
    if (roomId.isEmpty && lastReadMessageId.isEmpty && rawReadAt.isEmpty) {
      return null;
    }

    return ChatReadReceiptData(
      roomId: roomId,
      readerAccountId: ChatService._firstNonEmpty([
        source['reader_account_id'],
      ]),
      readerRole: ChatService._normalizeSenderRole(
        ChatService._firstNonEmpty([source['reader_role']], fallback: 'user'),
      ),
      lastReadMessageId: lastReadMessageId,
      readAt: ChatService._dateTimeFromAny(rawReadAt),
    );
  }
}

class ChatSessionSummary {
  const ChatSessionSummary({
    required this.roomId,
    required this.counterpartName,
    required this.counterpartAvatarUrl,
    required this.counterpartAccountId,
    required this.counterpartCountry,
    required this.counterpartCountryCode,
    required this.counterpartRole,
    required this.channelType,
    required this.lastMessageText,
    required this.lastMessageTimeLabel,
    required this.isActiveNow,
    required this.status,
    required this.unreadCount,
    this.isMeetChat = false,
  });

  final String roomId;
  final String counterpartName;
  final String counterpartAvatarUrl;
  final String counterpartAccountId;
  final String counterpartCountry;
  final String counterpartCountryCode;
  final String counterpartRole;
  final String channelType;
  final String lastMessageText;
  final String lastMessageTimeLabel;
  final bool isActiveNow;
  final String status;
  final int unreadCount;

  /// The free chat room of an accepted meetup booking, not a paid chat.
  final bool isMeetChat;

  /// Still waiting for the talent's first reply. The chat window only starts
  /// when the talent replies, so the server reports it as not active yet.
  bool get isWaitingForTalent => status.trim().toLowerCase() == 'pending';

  /// Can be opened and written in: running now, or waiting for the reply.
  bool get isOpen => isActiveNow || isWaitingForTalent;
}

/// A photo or voice note attached to a chat message.
class ChatMedia {
  const ChatMedia({
    required this.path,
    required this.mimeType,
    required this.sizeBytes,
    required this.durationSeconds,
  });

  /// Relative to the API base; downloading it needs the login.
  final String path;
  final String mimeType;
  final int sizeBytes;
  final int? durationSeconds;

  static ChatMedia? tryParse(Object? value) {
    if (value is! Map) {
      return null;
    }
    final path = value['url']?.toString().trim() ?? '';
    if (path.isEmpty) {
      return null;
    }
    return ChatMedia(
      path: path,
      mimeType: value['mime_type']?.toString() ?? '',
      sizeBytes: (value['size_bytes'] as num?)?.toInt() ?? 0,
      durationSeconds: (value['duration_seconds'] as num?)?.toInt(),
    );
  }
}

class ChatMessageData {
  const ChatMessageData({
    required this.id,
    required this.roomId,
    required this.text,
    required this.senderRole,
    required this.senderAccountId,
    required this.timestampLabel,
    required this.createdAt,
    required this.roomStatus,
    required this.clientMessageId,
    this.messageType = 'text',
    this.media,
    this.caption = '',
    this.replyTo,
  });

  /// The quoted message this one replies to, like WhatsApp.
  final ChatReplyPreview? replyTo;

  /// text, image or voice.
  final String messageType;
  final ChatMedia? media;

  /// The text under a photo ([text] holds a label such as "📷 Foto").
  final String caption;

  bool get isImage => messageType == 'image' && media != null;
  bool get isVoice => messageType == 'voice' && media != null;

  final String id;
  final String roomId;
  final String text;
  final String senderRole;
  final String senderAccountId;
  final String timestampLabel;
  final DateTime createdAt;
  final String roomStatus;
  final String clientMessageId;
}

/// The quoted message above a reply.
class ChatReplyPreview {
  const ChatReplyPreview({
    required this.id,
    required this.senderAccountId,
    required this.senderRole,
    required this.messageType,
    required this.text,
  });

  final String id;
  final String senderAccountId;
  final String senderRole;
  final String messageType;

  /// The text, or a label such as "📷 Foto". Empty when the original is gone.
  final String text;

  static ChatReplyPreview? tryParse(dynamic value) {
    if (value is! Map) {
      return null;
    }
    final id = value['id']?.toString().trim() ?? '';
    if (id.isEmpty) {
      return null;
    }
    return ChatReplyPreview(
      id: id,
      senderAccountId: value['sender_account_id']?.toString() ?? '',
      senderRole: value['sender_role']?.toString().toLowerCase() ?? '',
      messageType: value['message_type']?.toString() ?? 'text',
      text: value['content']?.toString() ?? '',
    );
  }

  /// A preview from a message on screen, before the server answers.
  factory ChatReplyPreview.of(ChatMessageData message) => ChatReplyPreview(
    id: message.id,
    senderAccountId: message.senderAccountId,
    senderRole: message.senderRole,
    messageType: message.messageType,
    text: message.text,
  );
}

/// How far the other side has the messages of a room: up to [deliveredAt]
/// on their phone (two grey ticks), up to [readAt] read (two blue ticks).
/// Same clock as the messages' createdAt.
class ChatTicks {
  const ChatTicks({this.deliveredAt, this.readAt});

  final DateTime? deliveredAt;
  final DateTime? readAt;

  bool isRead(ChatMessageData message) =>
      readAt != null && !readAt!.isBefore(message.createdAt);

  bool isDelivered(ChatMessageData message) =>
      isRead(message) ||
      (deliveredAt != null && !deliveredAt!.isBefore(message.createdAt));

  /// Only moves forward: a late or older answer never takes ticks away.
  ChatTicks merge({DateTime? deliveredAt, DateTime? readAt}) {
    DateTime? later(DateTime? a, DateTime? b) =>
        a == null ? b : (b == null || a.isAfter(b) ? a : b);
    final read = later(this.readAt, readAt);
    return ChatTicks(
      deliveredAt: later(later(this.deliveredAt, deliveredAt), read),
      readAt: read,
    );
  }
}

class ChatReadReceiptData {
  const ChatReadReceiptData({
    required this.roomId,
    required this.readerAccountId,
    required this.readerRole,
    required this.lastReadMessageId,
    required this.readAt,
  });

  final String roomId;
  final String readerAccountId;
  final String readerRole;
  final String lastReadMessageId;
  final DateTime readAt;
}

class _ChatParticipant {
  const _ChatParticipant({
    required this.name,
    required this.avatarUrl,
    required this.accountId,
    required this.country,
    required this.countryCode,
    required this.role,
  });

  final String name;
  final String avatarUrl;
  final String accountId;
  final String country;
  final String countryCode;
  final String role;
}

class _PendingOutgoingMessage {
  const _PendingOutgoingMessage({
    required this.clientMessageId,
    required this.roomId,
    required this.content,
    required this.senderRole,
    required this.senderAccountId,
    required this.createdAt,
    required this.completer,
    required this.timeout,
  });

  final String clientMessageId;
  final String roomId;
  final String content;
  final String senderRole;
  final String senderAccountId;
  final DateTime createdAt;
  final Completer<ChatMessageData> completer;
  final Timer timeout;
}

class TalentPresenceChange {
  const TalentPresenceChange({required this.accountId, required this.isOnline});

  final String accountId;

  /// The talent's own online switch, which the talent list shows.
  final bool isOnline;

  static TalentPresenceChange? tryParse(dynamic payload) {
    if (payload is! Map) {
      return null;
    }
    final accountId = payload['account_id']?.toString().trim() ?? '';
    final isOnline = payload['is_online_setting'] ?? payload['is_online'];
    if (accountId.isEmpty || isOnline is! bool) {
      return null;
    }
    return TalentPresenceChange(accountId: accountId, isOnline: isOnline);
  }
}
