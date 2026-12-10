import 'package:kongja/core/utils/country_code.dart';
import 'dart:async';
import 'dart:convert';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/auth_session.dart';
import '../config/api_config.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'session_extension.dart';
import '../l10n/app_language.dart';

class TelephoneSessionService {
  TelephoneSessionService._();

  static const Duration _sessionCacheMaxAge = Duration(minutes: 1);
  static final TelephoneCallRealtimeClient realtime =
      TelephoneCallRealtimeClient.instance;

  static Future<TelephoneSessionDetail> createOrReuseSession({
    required String talentAccountId,
  }) async {
    final trimmedTalentAccountId = talentAccountId.trim();
    if (trimmedTalentAccountId.isEmpty) {
      throw AuthServiceException(
        tr('Talent ID not found.', 'ID talent tidak ditemukan.'),
      );
    }

    final existingSession = await _findReusableSession(
      talentAccountId: trimmedTalentAccountId,
    );
    if (existingSession != null) {
      return existingSession;
    }

    final response = await ApiClient.postJson(
      '/meet-requests',
      body: {
        'talent_account_id': trimmedTalentAccountId,
        'channel_type': 'telephone',
      },
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response.body,
          fallback: tr(
            'Failed to create the phone session.',
            'Gagal membuat sesi telepon.',
          ),
        ),
      );
    }

    invalidateCache();

    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final roomId = _resolveCreatedRoomId(decoded);
    if (roomId.isNotEmpty) {
      return getSessionDetail(roomId, forceRefresh: true);
    }

    final createdSession = await _findCreatedSession(
      talentAccountId: trimmedTalentAccountId,
    );
    if (createdSession != null) {
      return createdSession;
    }

    if (roomId.isEmpty) {
      throw AuthServiceException(
        tr(
          'The phone session was created, but its room ID was not found.',
          'Sesi telepon berhasil dibuat tetapi ruang ID tidak ditemukan.',
        ),
      );
    }

    return getSessionDetail(roomId, forceRefresh: true);
  }

  static Future<List<TelephoneSessionListItem>> getSessions({
    bool forceRefresh = false,
  }) async {
    final decoded = await ApiClient.getJson(
      '/call-sessions',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: _sessionCacheMaxAge,
    );

    final candidates = <dynamic>[];
    if (decoded is Map<String, dynamic>) {
      candidates.addAll([
        decoded['data'],
        decoded['items'],
        decoded['results'],
      ]);
    } else {
      candidates.add(decoded);
    }

    for (final candidate in candidates) {
      if (candidate is List) {
        return candidate
            .map(_parseSessionListItem)
            .whereType<TelephoneSessionListItem>()
            .toList(growable: false);
      }
    }

    final singleItem = _parseSessionListItem(decoded);
    if (singleItem != null) {
      return [singleItem];
    }

    return const [];
  }

  static Future<TelephoneSessionDetail> getSessionDetail(
    String roomId, {
    bool forceRefresh = false,
  }) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      throw AuthServiceException(
        tr(
          'Invalid phone session room ID.',
          'Ruang ID sesi telepon tidak valid.',
        ),
      );
    }

    final decoded = await ApiClient.getJson(
      '/sessions/$trimmedRoomId',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: const Duration(seconds: 10),
    );

    final parsed = _parseSessionDetail(decoded);
    if (parsed != null) {
      return parsed;
    }

    throw AuthServiceException(
      tr(
        'Phone session details not found or unreadable.',
        'Detail sesi telepon tidak ditemukan atau tidak bisa dibaca.',
      ),
    );
  }

  static Future<TelephoneLiveKitAccess> getLiveKitAccess(
    String roomId, {
    bool forceRefresh = true,
    TelephoneLiveKitInfo? fallbackInfo,
  }) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      throw AuthServiceException(
        tr('Invalid LiveKit room ID.', 'Ruang ID LiveKit tidak valid.'),
      );
    }

    final decoded = await ApiClient.getJson(
      '/sessions/$trimmedRoomId/livekit-access',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: const Duration(seconds: 10),
    );

    final parsed = _parseLiveKitAccess(decoded, fallbackInfo: fallbackInfo);
    if (parsed != null) {
      return parsed;
    }

    throw AuthServiceException(
      tr(
        'LiveKit access not found for this phone session.',
        'Akses LiveKit tidak ditemukan untuk sesi telepon ini.',
      ),
    );
  }

  static Future<TelephoneSessionDetail> ring(String roomId) async {
    return _postAction(roomId, '/call/$roomId/ring');
  }

  static Future<TelephoneSessionDetail> accept(String roomId) async {
    return _postAction(roomId, '/call/$roomId/accept');
  }

  static Future<TelephoneSessionDetail> reject(String roomId) async {
    return _postAction(roomId, '/call/$roomId/reject');
  }

  static Future<TelephoneSessionDetail> endCall(String roomId) async {
    return _postAction(roomId, '/call/$roomId/end');
  }

  static Future<TelephoneSessionDetail> endTransaction(String roomId) async {
    return _postAction(roomId, '/call/$roomId/end-transaction');
  }

  /// Buys one more package for a telephone or video session. [expectedCoinAmount]
  /// is the price the user saw; the server refuses if it has changed.
  static Future<TelephoneSessionDetail> extend(
    String roomId, {
    required int expectedCoinAmount,
  }) {
    return _postAction(
      roomId,
      '/sessions/${roomId.trim()}/extend',
      body: {'expected_coin_amount': expectedCoinAmount},
    );
  }

  /// Reports a problem with a telephone or video session. The coins stay on hold
  /// until an admin decides.
  static Future<TelephoneSessionDetail> report(
    String roomId, {
    required String reason,
    String details = '',
  }) {
    return _postAction(
      roomId,
      '/sessions/${roomId.trim()}/report',
      body: {
        'reason': reason,
        if (details.trim().isNotEmpty) 'details': details.trim(),
      },
    );
  }

  static String extractMessage(String body, {required String fallback}) {
    return _extractMessage(body, fallback: fallback);
  }

  static String extractFirstNonEmpty(
    List<dynamic> values, {
    String fallback = '',
  }) {
    return _firstNonEmpty(values, fallback: fallback);
  }

  static Map<String, dynamic> nestedMap(dynamic parent, String key) {
    return _nestedMap(parent, key);
  }

  static void invalidateCache([String? roomId]) {
    ApiClient.invalidateCache('/call-sessions');
    final trimmedRoomId = roomId?.trim() ?? '';
    if (trimmedRoomId.isNotEmpty) {
      ApiClient.invalidateCache('/sessions/$trimmedRoomId');
      ApiClient.invalidateCache('/sessions/$trimmedRoomId/livekit-access');
    }
  }

  static Future<TelephoneSessionDetail?> _findReusableSession({
    required String talentAccountId,
  }) async {
    final sessions = await getSessions(forceRefresh: true);
    for (final session in sessions) {
      if (session.counterpartAccountId != talentAccountId) {
        continue;
      }

      if (session.status == 'completed' ||
          session.status == 'cancelled' ||
          session.status == 'rejected') {
        continue;
      }

      return getSessionDetail(session.roomId, forceRefresh: true);
    }

    return null;
  }

  static Future<TelephoneSessionDetail?> _findCreatedSession({
    required String talentAccountId,
  }) async {
    final sessions = await getSessions(forceRefresh: true);
    final matchingSessions = sessions.where(
      (session) => session.counterpartAccountId == talentAccountId,
    );

    TelephoneSessionListItem? latestSession;
    for (final session in matchingSessions) {
      if (latestSession == null) {
        latestSession = session;
        continue;
      }

      final candidateUpdatedAt = session.updatedAt;
      final currentUpdatedAt = latestSession.updatedAt;
      if (candidateUpdatedAt != null && currentUpdatedAt != null) {
        if (candidateUpdatedAt.isAfter(currentUpdatedAt)) {
          latestSession = session;
        }
        continue;
      }

      if (candidateUpdatedAt != null && currentUpdatedAt == null) {
        latestSession = session;
      }
    }

    if (latestSession == null) {
      return null;
    }

    return getSessionDetail(latestSession.roomId, forceRefresh: true);
  }

  static Future<TelephoneSessionDetail> _postAction(
    String roomId,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final trimmedRoomId = roomId.trim();
    final response = await ApiClient.postJson(
      path,
      body: body,
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response.body,
          fallback: tr(
            'Phone session action failed.',
            'Aksi sesi telepon gagal.',
          ),
        ),
      );
    }

    invalidateCache(trimmedRoomId);
    // Answering, extending, finishing and reporting move coins.
    ApiClient.invalidateCache('/wallets/user');
    return getSessionDetail(trimmedRoomId, forceRefresh: true);
  }

  static TelephoneSessionListItem? parseVideoSessionListItem(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }

    final roomId = _extractRoomId(value);
    if (roomId.isEmpty) {
      return null;
    }

    final participant = _resolveCounterpart(value);
    final channelType = _normalizeChannelType(
      _firstNonEmpty([value['channel_type'], value['type']]),
    );
    if (channelType != 'video') {
      return null;
    }

    return TelephoneSessionListItem(
      roomId: roomId,
      counterpartName: participant.name,
      counterpartAvatarUrl: participant.avatarUrl,
      counterpartAccountId: participant.accountId,
      counterpartCountryCode: participant.countryCode,
      status: _firstNonEmpty([value['status']], fallback: 'pending'),
      callStatus: _firstNonEmpty([
        _nestedMap(value, 'call_session')['status'],
      ], fallback: 'idle'),
      remainingDurationSeconds: _intValue(
        _nestedMap(value, 'call_session')['remaining_duration_seconds'],
      ),
      validUntil: _dateTimeFromAny(
        _nestedMap(value, 'call_session')['valid_until'],
      ),
      closedReason: _firstNonEmpty([
        _nestedMap(value, 'call_session')['closed_reason'],
      ]),
      updatedAt: _dateTimeFromAny(
        _firstNonEmpty([value['updated_at'], value['created_at']]),
      ),
    );
  }

  static TelephoneSessionListItem? _parseSessionListItem(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }

    final roomId = _extractRoomId(value);
    if (roomId.isEmpty) {
      return null;
    }

    final participant = _resolveCounterpart(value);
    final channelType = _normalizeChannelType(
      _firstNonEmpty([value['channel_type'], value['type']]),
    );
    if (channelType != 'telephone') {
      return null;
    }

    return TelephoneSessionListItem(
      roomId: roomId,
      counterpartName: participant.name,
      counterpartAvatarUrl: participant.avatarUrl,
      counterpartAccountId: participant.accountId,
      counterpartCountryCode: participant.countryCode,
      status: _firstNonEmpty([value['status']], fallback: 'pending'),
      callStatus: _firstNonEmpty([
        _nestedMap(value, 'call_session')['status'],
      ], fallback: 'idle'),
      remainingDurationSeconds: _intValue(
        _nestedMap(value, 'call_session')['remaining_duration_seconds'],
      ),
      validUntil: _dateTimeFromAny(
        _nestedMap(value, 'call_session')['valid_until'],
      ),
      closedReason: _firstNonEmpty([
        _nestedMap(value, 'call_session')['closed_reason'],
      ]),
      updatedAt: _dateTimeFromAny(
        _firstNonEmpty([value['updated_at'], value['created_at']]),
      ),
    );
  }

  static TelephoneSessionDetail? _parseSessionDetail(dynamic value) {
    if (value is Map<String, dynamic>) {
      final roomId = _extractRoomId(value);
      if (roomId.isEmpty) {
        final nested = value['data'];
        if (nested != null && nested != value) {
          return _parseSessionDetail(nested);
        }
        return null;
      }

      final participant = _resolveCounterpart(value);
      final callSession = _nestedMap(value, 'call_session');
      final permissions = _nestedMap(value, 'permissions');
      final liveKit = _nestedMap(value, 'livekit');
      final billing = _nestedMap(value, 'billing');
      final packageCoinAmount = billing['package_coin_amount'];

      return TelephoneSessionDetail(
        roomId: roomId,
        counterpartName: participant.name,
        counterpartAvatarUrl: participant.avatarUrl,
        counterpartAccountId: participant.accountId,
        status: _firstNonEmpty([value['status']], fallback: 'pending'),
        callStatus: _firstNonEmpty([callSession['status']], fallback: 'idle'),
        allocatedDurationSeconds: _intValue(
          callSession['allocated_duration_seconds'],
        ),
        remainingDurationSeconds: _intValue(
          callSession['remaining_duration_seconds'],
        ),
        validUntil: _dateTimeFromAny(callSession['valid_until']),
        deadlineAt: _dateTimeFromAny(callSession['deadline_at']),
        sessionEndsAt: _dateTimeFromAny(callSession['session_ends_at']),
        closedReason: _firstNonEmpty([callSession['closed_reason']]),
        canRing: _boolValue(permissions['can_ring']),
        canAccept: _boolValue(permissions['can_accept']),
        canEnd: _boolValue(permissions['can_end']),
        canEndTransaction: _boolValue(permissions['can_end_transaction']),
        canReject: _boolValue(permissions['can_reject']),
        canExtend: _boolValue(permissions['can_extend']),
        canReport: _boolValue(permissions['can_report']),
        canAnswerExtension: _boolValue(permissions['can_answer_extension']),
        extensionRequest: SessionExtensionRequest.fromJson(
          value['extension_request'],
        ),
        ringExpiresAt: _dateTimeFromAny(callSession['ring_expires_at']),
        billing: TelephoneSessionBilling(
          coinStatus: _firstNonEmpty([
            billing['coin_status'],
          ], fallback: 'none'),
          coinsHeld: _intValue(billing['coins_held']),
          packageCoinAmount: packageCoinAmount == null
              ? null
              : _intValue(packageCoinAmount),
          packageDurationSeconds: _intValue(
            billing['package_duration_seconds'],
          ),
          isUnderReview: _boolValue(billing['is_under_review']),
          reportDecision: _firstNonEmpty([billing['report_decision']]),
        ),
        liveKit: TelephoneLiveKitInfo(
          enabled: _boolValue(liveKit['enabled']),
          serverUrl: _firstNonEmpty([liveKit['server_url'], liveKit['url']]),
          roomName: _firstNonEmpty([
            liveKit['room_name'],
            liveKit['name'],
          ], fallback: roomId),
          tokenEndpoint: _firstNonEmpty([
            liveKit['token_endpoint'],
            liveKit['access_endpoint'],
          ]),
          participantIdentity: _firstNonEmpty([
            liveKit['participant_identity'],
            liveKit['identity'],
          ]),
          audioOnly: _boolValue(liveKit['audio_only']) || liveKit.isEmpty,
        ),
      );
    }

    return null;
  }

  static TelephoneLiveKitAccess? _parseLiveKitAccess(
    dynamic value, {
    TelephoneLiveKitInfo? fallbackInfo,
  }) {
    if (value is Map<String, dynamic>) {
      final nested = value['data'];
      if (nested != null && !identical(nested, value)) {
        final nestedParsed = _parseLiveKitAccess(
          nested,
          fallbackInfo: fallbackInfo,
        );
        if (nestedParsed != null) {
          return nestedParsed;
        }
      }

      final token = _firstNonEmpty([
        value['access_token'],
        value['participant_token'],
        value['token'],
        value['jwt'],
      ]);
      final liveKit = _nestedMap(value, 'livekit');
      final serverUrl = _firstNonEmpty([
        value['server_url'],
        liveKit['server_url'],
        fallbackInfo?.serverUrl,
      ]);
      final roomName = _firstNonEmpty([
        value['room_name'],
        liveKit['room_name'],
        fallbackInfo?.roomName,
      ]);

      if (token.isEmpty || serverUrl.isEmpty || roomName.isEmpty) {
        return null;
      }

      return TelephoneLiveKitAccess(
        token: token,
        serverUrl: serverUrl,
        roomName: roomName,
        participantIdentity: _firstNonEmpty([
          value['participant_identity'],
          liveKit['participant_identity'],
          fallbackInfo?.participantIdentity,
        ]),
        audioOnly:
            _boolValue(value['audio_only']) ||
            _boolValue(liveKit['audio_only']) ||
            (fallbackInfo?.audioOnly ?? false),
      );
    }

    return null;
  }

  static _TelephoneParticipant _resolveCounterpart(Map<String, dynamic> value) {
    final role = AuthSession.instance.role?.trim().toLowerCase() ?? 'user';
    final roleSpecific = role == 'talent'
        ? _participantFromAny(value['user'])
        : _participantFromAny(value['talent']);
    if (roleSpecific.accountId.isNotEmpty || roleSpecific.name.isNotEmpty) {
      return roleSpecific;
    }

    return _participantFromAny(value['counterpart'])
        .merge(_participantFromAny(value['participant']))
        .merge(
          _participantFromAny({
            'name': role == 'talent'
                ? _firstNonEmpty([value['user_name'], value['customer_name']])
                : _firstNonEmpty([
                    value['talent_name'],
                    value['talent_stage_name'],
                  ]),
            'avatar_url': role == 'talent'
                ? _firstNonEmpty([
                    value['user_avatar_url'],
                    value['customer_avatar_url'],
                  ])
                : _firstNonEmpty([
                    value['talent_avatar_url'],
                    value['avatar_url'],
                  ]),
            'account_id': role == 'talent'
                ? _firstNonEmpty([
                    value['user_account_id'],
                    value['customer_account_id'],
                  ])
                : _firstNonEmpty([
                    value['talent_account_id'],
                    value['account_id'],
                  ]),
            'country_code': role == 'talent'
                ? _firstNonEmpty([
                    value['user_country_code'],
                    value['customer_country_code'],
                  ])
                : _firstNonEmpty([value['talent_country_code']]),
          }),
        );
  }

  static _TelephoneParticipant _participantFromAny(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return const _TelephoneParticipant();
    }

    return _TelephoneParticipant(
      name: _firstNonEmpty([
        value['name'],
        value['stage_name'],
        value['display_name'],
      ]),
      avatarUrl: _firstNonEmpty([
        value['avatar_url'],
        value['avatar'],
        value['image_url'],
      ]),
      accountId: _firstNonEmpty([value['account_id'], value['id']]),
      countryCode: countryCodeFor(
        code: value['country_code'],
        country: value['country'],
        phoneCode: value['phone_country_code'],
      ),
    );
  }

  static String _extractRoomId(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return '';
    }

    return _firstNonEmpty([
      value['room_id'],
      value['session_id'],
      _nestedMap(value, 'room')['room_id'],
      _nestedMap(value, 'room')['id'],
      value['id'],
    ]);
  }

  static String _resolveCreatedRoomId(dynamic value) {
    final directRoomId = _extractRoomId(value);
    if (directRoomId.isNotEmpty) {
      return directRoomId;
    }

    if (value is! Map<String, dynamic>) {
      return '';
    }

    for (final nestedKey in const [
      'data',
      'item',
      'result',
      'session',
      'room',
    ]) {
      final nestedValue = value[nestedKey];
      if (nestedValue == null || identical(nestedValue, value)) {
        continue;
      }

      final nestedRoomId = _resolveCreatedRoomId(nestedValue);
      if (nestedRoomId.isNotEmpty) {
        return nestedRoomId;
      }
    }

    return '';
  }

  static Map<String, dynamic> _nestedMap(
    Map<String, dynamic> source,
    String key,
  ) {
    final value = source[key];
    if (value is Map<String, dynamic>) {
      return value;
    }
    return const {};
  }

  static String _normalizeChannelType(String value) {
    final normalized = value.trim().toLowerCase();
    switch (normalized) {
      case 'telephone':
      case 'voice':
      case 'voice_call':
      case 'call':
      case 'audio':
        return 'telephone';
      default:
        return normalized;
    }
  }

  static String _extractMessage(String body, {required String fallback}) {
    throwIfNotEnoughCoins(body);
    if (body.trim().isEmpty) {
      return fallback;
    }

    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'] ?? decoded['error'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } catch (_) {
      return body;
    }

    return fallback;
  }

  static String _firstNonEmpty(
    Iterable<dynamic> values, {
    String fallback = '',
  }) {
    for (final value in values) {
      final stringValue = _stringValue(value);
      if (stringValue.isNotEmpty) {
        return stringValue;
      }
    }
    return fallback;
  }

  static String _stringValue(dynamic value) {
    if (value == null) {
      return '';
    }
    if (value is String) {
      return value.trim();
    }
    return value.toString().trim();
  }

  static int _intValue(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse(_stringValue(value)) ?? 0;
  }

  static bool _boolValue(dynamic value) {
    if (value is bool) {
      return value;
    }
    final normalized = _stringValue(value).toLowerCase();
    return normalized == 'true' || normalized == '1';
  }

  static DateTime? _dateTimeFromAny(dynamic value) {
    final stringValue = _stringValue(value);
    if (stringValue.isEmpty) {
      return null;
    }
    return DateTime.tryParse(stringValue)?.toLocal();
  }
}

class TelephoneSessionListItem {
  const TelephoneSessionListItem({
    required this.roomId,
    required this.counterpartName,
    required this.counterpartAvatarUrl,
    required this.counterpartAccountId,
    required this.counterpartCountryCode,
    required this.status,
    required this.callStatus,
    required this.remainingDurationSeconds,
    required this.validUntil,
    required this.closedReason,
    required this.updatedAt,
  });

  final String roomId;
  final String counterpartName;
  final String counterpartAvatarUrl;
  final String counterpartAccountId;
  final String counterpartCountryCode;
  final String status;
  final String callStatus;
  final int remainingDurationSeconds;
  final DateTime? validUntil;
  final String closedReason;
  final DateTime? updatedAt;
}

class TelephoneSessionDetail {
  const TelephoneSessionDetail({
    required this.roomId,
    required this.counterpartName,
    required this.counterpartAvatarUrl,
    required this.counterpartAccountId,
    required this.status,
    required this.callStatus,
    required this.allocatedDurationSeconds,
    required this.remainingDurationSeconds,
    required this.validUntil,
    required this.deadlineAt,
    required this.closedReason,
    required this.canRing,
    required this.canAccept,
    required this.canEnd,
    required this.canEndTransaction,
    required this.liveKit,
    this.canReject = false,
    this.canExtend = false,
    this.canReport = false,
    this.ringExpiresAt,
    this.sessionEndsAt,
    this.billing = const TelephoneSessionBilling(),
    this.extensionRequest,
    this.canAnswerExtension = false,
  });

  final String roomId;
  final String counterpartName;
  final String counterpartAvatarUrl;
  final String counterpartAccountId;
  final String status;
  final String callStatus;
  final int allocatedDurationSeconds;
  final int remainingDurationSeconds;
  final DateTime? validUntil;
  final DateTime? deadlineAt;
  final String closedReason;
  final bool canRing;
  final bool canAccept;
  final bool canEnd;
  final bool canEndTransaction;
  final bool canReject;
  final bool canExtend;
  final bool canReport;
  final DateTime? ringExpiresAt;

  /// When the paid hour ends, connected or not. Counted from the talent's
  /// first answer; null before that and for older sessions.
  final DateTime? sessionEndsAt;
  final TelephoneSessionBilling billing;
  final TelephoneLiveKitInfo liveKit;

  /// The user's last request for one more hour; the talent answers it.
  final SessionExtensionRequest? extensionRequest;

  /// Talent: a request for one more hour waits for an answer.
  final bool canAnswerExtension;
}

/// Coins of a telephone or video session. Coins are held from the first answer
/// and only go to the talent when the user finishes, the time runs out, or the
/// 24-hour validity ends.
class TelephoneSessionBilling {
  const TelephoneSessionBilling({
    this.coinStatus = 'none',
    this.coinsHeld = 0,
    this.packageCoinAmount,
    this.packageDurationSeconds = 3600,
    this.isUnderReview = false,
    this.reportDecision = '',
  });

  /// none, held, paid or refunded.
  final String coinStatus;
  final int coinsHeld;

  /// Price of one package today, or null when the talent has no price.
  final int? packageCoinAmount;
  final int packageDurationSeconds;
  final bool isUnderReview;
  final String reportDecision;
}

class TelephoneLiveKitInfo {
  const TelephoneLiveKitInfo({
    required this.enabled,
    required this.serverUrl,
    required this.roomName,
    required this.tokenEndpoint,
    required this.participantIdentity,
    required this.audioOnly,
  });

  const TelephoneLiveKitInfo.disabled()
    : enabled = false,
      serverUrl = '',
      roomName = '',
      tokenEndpoint = '',
      participantIdentity = '',
      audioOnly = true;

  final bool enabled;
  final String serverUrl;
  final String roomName;
  final String tokenEndpoint;
  final String participantIdentity;
  final bool audioOnly;
}

class TelephoneLiveKitAccess {
  const TelephoneLiveKitAccess({
    required this.token,
    required this.serverUrl,
    required this.roomName,
    required this.participantIdentity,
    required this.audioOnly,
  });

  final String token;
  final String serverUrl;
  final String roomName;
  final String participantIdentity;
  final bool audioOnly;
}

class _TelephoneParticipant {
  const _TelephoneParticipant({
    this.name = '',
    this.avatarUrl = '',
    this.accountId = '',
    this.countryCode = 'US',
  });

  final String name;
  final String avatarUrl;
  final String accountId;
  final String countryCode;

  _TelephoneParticipant merge(_TelephoneParticipant other) {
    return _TelephoneParticipant(
      name: name.isNotEmpty ? name : other.name,
      avatarUrl: avatarUrl.isNotEmpty ? avatarUrl : other.avatarUrl,
      accountId: accountId.isNotEmpty ? accountId : other.accountId,
      countryCode: countryCode.isNotEmpty ? countryCode : other.countryCode,
    );
  }
}

class TelephoneCallRealtimeClient {
  TelephoneCallRealtimeClient._();

  static final TelephoneCallRealtimeClient instance =
      TelephoneCallRealtimeClient._();

  final StreamController<TelephoneCallEvent> _eventController =
      StreamController<TelephoneCallEvent>.broadcast();
  io.Socket? _socket;
  String _token = '';
  final Set<String> _joinedRooms = <String>{};

  Stream<TelephoneCallEvent> get eventStream => _eventController.stream;

  Future<void> connect() async {
    final token = AuthSession.instance.accessToken ?? '';
    final socketUrl = '${ApiConfig.socketBaseUrl}/call';

    if (_socket != null && _token != token) {
      _socket?.dispose();
      _socket = null;
      _token = '';
      _joinedRooms.clear();
    }

    if (_socket != null) {
      await _waitForConnection(_socket!);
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

    _socket = socket;
    _token = token;
    _bindEvents(socket);
    await _waitForConnection(socket);
  }

  Future<void> ensureRoomSubscription(String roomId) async {
    final trimmedRoomId = roomId.trim();
    if (trimmedRoomId.isEmpty) {
      return;
    }

    await connect();
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw AuthServiceException(
        tr(
          'The realtime phone connection is not ready.',
          'Koneksi waktu nyata telepon belum siap.',
        ),
      );
    }

    if (_joinedRooms.add(trimmedRoomId)) {
      socket.emitWithAck('join_room', {'room_id': trimmedRoomId}, ack: (_) {});
    }
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    _token = '';
    _joinedRooms.clear();
  }

  void _bindEvents(io.Socket socket) {
    socket.on('connect_error', (dynamic payload) {
      _eventController.add(
        TelephoneCallEvent(
          event: 'connect_error',
          roomId: '',
          payload: payload,
        ),
      );
    });

    for (final event in const [
      'call_ringing',
      'call_accepted',
      'call_rejected',
      'call_missed',
      'call_ended',
      'call_auto_ended',
      'call_transaction_completed',
      'call_extended',
      'call_extension_requested',
      'call_extension_rejected',
      'call_extension_failed',
      'call_reported',
    ]) {
      socket.on(event, (dynamic payload) {
        _eventController.add(
          TelephoneCallEvent(
            event: event,
            roomId: _extractEventRoomId(payload),
            payload: payload,
          ),
        );
      });
    }
  }

  Future<void> _waitForConnection(io.Socket socket) async {
    final completer = Completer<void>();

    void handleConnect(dynamic _) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    void handleConnectError(dynamic error) {
      if (!completer.isCompleted) {
        completer.completeError(
          AuthServiceException(
            error?.toString() ??
                tr('Phone connection failed.', 'Koneksi telepon gagal.'),
          ),
        );
      }
    }

    socket.once('connect', handleConnect);
    socket.once('connect_error', handleConnectError);
    socket.connect();

    if (socket.connected && !completer.isCompleted) {
      completer.complete();
    }

    await completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        throw AuthServiceException(
          tr(
            'The realtime phone connection timed out.',
            'Koneksi waktu nyata telepon waktu habis.',
          ),
        );
      },
    );
  }

  String _extractEventRoomId(dynamic payload) {
    if (payload is Map<String, dynamic>) {
      return TelephoneSessionService._firstNonEmpty([
        payload['room_id'],
        payload['session_id'],
        TelephoneSessionService._nestedMap(payload, 'data')['room_id'],
        // Session events carry the whole room, whose id is the room id.
        payload['id'],
      ]);
    }
    return '';
  }
}

class TelephoneCallEvent {
  const TelephoneCallEvent({
    required this.event,
    required this.roomId,
    required this.payload,
  });

  final String event;
  final String roomId;
  final dynamic payload;
}
