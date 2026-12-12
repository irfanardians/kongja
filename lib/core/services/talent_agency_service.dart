import 'dart:convert';

import 'api_client.dart';
import '../l10n/app_language.dart';

/// A talent of the same agency, as other members see them: age only,
/// never the date of birth.
class TalentAgencyMember {
  const TalentAgencyMember({
    required this.accountId,
    required this.stageName,
    this.avatarUrl,
    this.gender = '',
    this.age,
    this.city,
    this.level = 'bronze',
    this.averageRating = 0,
    this.reviewCount = 0,
    this.isMe = false,
  });

  final String accountId;
  final String stageName;
  final String? avatarUrl;
  final String gender;
  final int? age;
  final String? city;
  final String level;
  final double averageRating;
  final int reviewCount;
  final bool isMe;

  factory TalentAgencyMember.fromJson(Map json) => TalentAgencyMember(
    accountId: json['account_id']?.toString() ?? '',
    stageName: json['stage_name']?.toString() ?? 'Talent',
    avatarUrl: _text(json['avatar_url']),
    gender: json['gender']?.toString() ?? '',
    age: (json['age'] as num?)?.toInt(),
    city: _text(json['city']),
    level: json['level']?.toString() ?? 'bronze',
    averageRating: (json['average_rating'] as num?)?.toDouble() ?? 0,
    reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
    isMe: json['is_me'] == true,
  );
}

/// The agency a talent belongs to now.
class TalentCurrentAgency {
  const TalentCurrentAgency({
    required this.accountId,
    required this.name,
    this.city,
    this.country,
    this.joinedAt,
    this.members = const [],
  });

  /// Every talent of the agency, the talent themself included.
  final List<TalentAgencyMember> members;

  final String accountId;
  final String name;
  final String? city;
  final String? country;
  final DateTime? joinedAt;

  factory TalentCurrentAgency.fromJson(Map json) => TalentCurrentAgency(
    accountId: json['account_id']?.toString() ?? '',
    name: json['agency_name']?.toString() ?? tr('Agency', 'Agensi'),
    city: _text(json['city']),
    country: _text(json['country']),
    joinedAt: _date(json['joined_at']),
    members: json['members'] is List
        ? (json['members'] as List)
              .whereType<Map>()
              .map(TalentAgencyMember.fromJson)
              .toList()
        : const [],
  );
}

/// An agency asking the talent to join it.
class TalentAgencyInvitation {
  const TalentAgencyInvitation({
    required this.id,
    required this.agencyName,
    this.agencyCity,
    this.agencyCountry,
    this.message,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String agencyName;
  final String? agencyCity;
  final String? agencyCountry;
  final String? message;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  factory TalentAgencyInvitation.fromJson(Map json) => TalentAgencyInvitation(
    id: json['id']?.toString() ?? '',
    agencyName: json['agency_name']?.toString() ?? tr('Agency', 'Agensi'),
    agencyCity: _text(json['agency_city']),
    agencyCountry: _text(json['agency_country']),
    message: _text(json['message']),
    createdAt: _date(json['created_at']),
    expiresAt: _date(json['expires_at']),
  );
}

/// A join (referral code) or leave request waiting for the agency.
class TalentAgencyRequest {
  const TalentAgencyRequest({
    required this.id,
    required this.kind,
    required this.agencyName,
    this.message,
    this.createdAt,
  });

  final String id;

  /// 'join' or 'leave'.
  final String kind;
  final String agencyName;
  final String? message;
  final DateTime? createdAt;

  bool get isJoin => kind == 'join';

  factory TalentAgencyRequest.fromJson(Map json) => TalentAgencyRequest(
    id: json['id']?.toString() ?? '',
    kind: json['kind']?.toString() ?? 'join',
    agencyName: json['agency_name']?.toString() ?? tr('Agency', 'Agensi'),
    message: _text(json['message']),
    createdAt: _date(json['created_at']),
  );
}

/// The latest answer to one of the talent's requests.
class TalentAgencyDecision {
  const TalentAgencyDecision({
    required this.kind,
    required this.status,
    this.decidedBy,
    this.note,
    this.decidedAt,
  });

  final String kind;

  /// 'approved' or 'rejected'.
  final String status;
  final String? decidedBy;
  final String? note;
  final DateTime? decidedAt;

  bool get isRejected => status == 'rejected';

  factory TalentAgencyDecision.fromJson(Map json) => TalentAgencyDecision(
    kind: json['kind']?.toString() ?? 'join',
    status: json['status']?.toString() ?? '',
    decidedBy: _text(json['decided_by']),
    note: _text(json['note']),
    decidedAt: _date(json['decided_at']),
  );
}

class TalentAgencyState {
  const TalentAgencyState({
    this.current,
    this.invitations = const [],
    this.requests = const [],
    this.lastDecision,
  });

  final TalentCurrentAgency? current;
  final List<TalentAgencyInvitation> invitations;
  final List<TalentAgencyRequest> requests;
  final TalentAgencyDecision? lastDecision;

  TalentAgencyRequest? get pendingJoin =>
      requests.where((item) => item.isJoin).firstOrNull;
  TalentAgencyRequest? get pendingLeave =>
      requests.where((item) => !item.isJoin).firstOrNull;

  factory TalentAgencyState.fromJson(Object? decoded) {
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! Map) {
      return const TalentAgencyState();
    }
    final current = data['current_agency'];
    final invitations = data['invitations'];
    final requests = data['pending_requests'];
    final decision = data['last_decision'];
    return TalentAgencyState(
      requests: requests is List
          ? requests.whereType<Map>().map(TalentAgencyRequest.fromJson).toList()
          : const [],
      lastDecision: decision is Map
          ? TalentAgencyDecision.fromJson(decision)
          : null,
      current: current is Map ? TalentCurrentAgency.fromJson(current) : null,
      invitations: invitations is List
          ? invitations
                .whereType<Map>()
                .map(TalentAgencyInvitation.fromJson)
                .toList()
          : const [],
    );
  }
}

/// The talent side of agency membership: invitations, joining, leaving.
class TalentAgencyService {
  TalentAgencyService._();

  static Future<TalentAgencyState> load() async {
    final response = await ApiClient.get('/talent/agency');
    return TalentAgencyState.fromJson(
      _decodeOrThrow(response.statusCode, response.body),
    );
  }

  static Future<void> accept(String invitationId) =>
      _post('/talent/agency/invitations/$invitationId/accept');

  static Future<void> decline(String invitationId) =>
      _post('/talent/agency/invitations/$invitationId/decline');

  /// Asks the agency to let the talent go; nothing changes until it agrees.
  static Future<void> requestLeave([String message = '']) => _post(
    '/talent/agency/leave',
    body: {if (message.trim().isNotEmpty) 'message': message.trim()},
  );

  /// Asks the agency with [referralCode] to accept the talent.
  static Future<void> requestJoin(String referralCode) => _post(
    '/talent/agency/join-requests',
    body: {'referral_code': referralCode.trim()},
  );

  static Future<void> cancelRequest(String requestId) =>
      _post('/talent/agency/requests/$requestId/cancel');

  static Future<void> _post(
    String path, {
    Map<String, dynamic> body = const {},
  }) async {
    final response = await ApiClient.postJson(
      path,
      body: body,
      authorized: true,
    );
    _decodeOrThrow(response.statusCode, response.body);
    // The profile shows the agency code: read it again next time.
    ApiClient.invalidateCache('/talent/me');
  }

  static Object? _decodeOrThrow(int status, String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      decoded = null;
    }
    if (status >= 200 && status < 300) {
      return decoded;
    }
    final raw = decoded is Map ? decoded['message'] : null;
    final message = raw is List ? raw.join(' ') : raw?.toString();
    throw ApiClientException(errorMessage(status, message));
  }

  /// Conflicts already come in Indonesian from the server; the rest are
  /// translated here.
  static String errorMessage(int status, String? serverMessage) {
    final text = serverMessage?.trim() ?? '';
    if (status == 409 && text.isNotEmpty) {
      return text;
    }
    if (status == 400 && text.toLowerCase().contains('referral')) {
      return tr(
        'Agency referral code not found. Please check the code.',
        'Kode referal agensi tidak ditemukan. Periksa lagi kodenya.',
      );
    }
    if (status == 404) {
      return tr(
        'Not found. It may have been cancelled or decided already.',
        'Data tidak ditemukan. Mungkin sudah dibatalkan atau diputuskan.',
      );
    }
    if (status == 409) {
      return tr(
        'This invitation is no longer valid.',
        'Undangan ini sudah tidak berlaku.',
      );
    }
    if (status == 401) {
      return tr(
        'Your session has ended. Please sign in again.',
        'Sesi kamu berakhir. Silakan masuk lagi.',
      );
    }
    return tr(
      'Something went wrong. Please try again shortly.',
      'Terjadi kesalahan. Coba lagi sebentar lagi.',
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();
