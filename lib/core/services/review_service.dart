import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'api_client.dart';
import 'auth_service.dart';
import '../l10n/app_language.dart';

/// A finished, paid session the signed-in account has not reviewed yet,
/// with the other person: a talent for a user, a user for a talent. Each
/// session is reviewed once.
class ReadyToReview {
  const ReadyToReview({
    required this.accountId,
    this.sessionId = '',
    this.sessionType = '',
    required this.displayName,
    required this.avatarUrl,
    required this.services,
    required this.lastFinishedAt,
  });

  final String accountId;

  /// The session to review; empty from an older backend.
  final String sessionId;

  /// chat, telephone, video or meet.
  final String sessionType;
  final String displayName;
  final String avatarUrl;

  /// chat, telephone, video and/or meet.
  final List<String> services;
  final DateTime? lastFinishedAt;

  factory ReadyToReview.fromJson(Map<String, dynamic> json) => ReadyToReview(
    accountId: json['account_id']?.toString() ?? '',
    sessionId: json['session_id']?.toString() ?? '',
    sessionType: json['session_type']?.toString() ?? '',
    displayName: json['display_name']?.toString().trim().isNotEmpty == true
        ? json['display_name'].toString().trim()
        : tr('Anonymous', 'Tanpa nama'),
    avatarUrl: ApiConfig.resolveExternalUrl(
      json['avatar_url']?.toString() ?? '',
    ),
    services: [
      for (final service in (json['services'] as List? ?? const []))
        service.toString(),
    ],
    lastFinishedAt: DateTime.tryParse(
      json['last_finished_at']?.toString() ?? '',
    )?.toLocal(),
  );

  /// "Chat & Telepon selesai"
  String get sessionLabel {
    final names = {
      'chat': tr('Chat', 'Obrolan'),
      'telephone': tr('Phone call', 'Telepon'),
      'video': tr('Video call', 'Panggilan video'),
      'meet': tr('Meetup', 'Pertemuan'),
    };
    final labels = [for (final service in services) names[service] ?? service];
    return labels.isEmpty
        ? tr('Session finished', 'Sesi selesai')
        : tr('${labels.join(' & ')} finished', '${labels.join(' & ')} selesai');
  }

  /// "Selesai hari ini", "Selesai kemarin" or "Selesai 3 hari lalu".
  String dateLabel({DateTime? now}) {
    final finishedAt = lastFinishedAt;
    if (finishedAt == null) {
      return tr('Finished', 'Selesai');
    }
    DateTime day(DateTime value) =>
        DateTime(value.year, value.month, value.day);
    final days = day(now ?? DateTime.now()).difference(day(finishedAt)).inDays;
    if (days <= 0) {
      return tr('Finished today', 'Selesai hari ini');
    }
    if (days == 1) {
      return tr('Finished yesterday', 'Selesai kemarin');
    }
    return tr('Finished $days days ago', 'Selesai $days hari lalu');
  }
}

/// One review someone received. Anonymous: there is no reviewer name or photo.
class ReceivedReview {
  const ReceivedReview({
    required this.id,
    required this.rating,
    required this.comment,
    required this.createdAt,
  });

  final String id;
  final int rating;
  final String comment;
  final DateTime? createdAt;

  /// The same review always gets the same animal, so the list looks varied
  /// without saying anything about who wrote it.
  String get emoji {
    const animals = ['🦊', '🐼', '🦁', '🐨', '🐰', '🐻', '🐯', '🦉'];
    return animals[id.hashCode.abs() % animals.length];
  }

  /// "Hari ini", "Kemarin", "3 hari lalu", "2 minggu lalu".
  String ageLabel({DateTime? now}) {
    final at = createdAt;
    if (at == null) {
      return '';
    }
    DateTime day(DateTime value) =>
        DateTime(value.year, value.month, value.day);
    final days = day(now ?? DateTime.now()).difference(day(at)).inDays;
    if (days <= 0) {
      return tr('Today', 'Hari ini');
    }
    if (days == 1) {
      return tr('Yesterday', 'Kemarin');
    }
    if (days < 7) {
      return tr('$days days ago', '$days hari lalu');
    }
    if (days < 30) {
      return tr('${days ~/ 7} weeks ago', '${days ~/ 7} minggu lalu');
    }
    return tr('${days ~/ 30} months ago', '${days ~/ 30} bulan lalu');
  }
}

/// The reviews the signed-in user or talent received, with their summary.
class ReceivedReviews {
  const ReceivedReviews({
    required this.averageRating,
    required this.reviewCount,
    required this.breakdown,
    required this.reviews,
  });

  static const empty = ReceivedReviews(
    averageRating: 0,
    reviewCount: 0,
    breakdown: {},
    reviews: [],
  );

  final double averageRating;
  final int reviewCount;

  /// Stars (1 to 5) to how many reviews gave them.
  final Map<int, int> breakdown;
  final List<ReceivedReview> reviews;

  /// "4.5", or "-" before the first review.
  String get averageLabel =>
      reviewCount == 0 ? '-' : averageRating.toStringAsFixed(1);

  factory ReceivedReviews.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'] is Map<String, dynamic>
        ? json['summary'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final breakdown = summary['rating_breakdown'] is Map
        ? summary['rating_breakdown'] as Map
        : const {};
    return ReceivedReviews(
      averageRating: (summary['average_rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (summary['review_count'] as num?)?.toInt() ?? 0,
      breakdown: {
        for (var stars = 1; stars <= 5; stars++)
          stars: (breakdown['$stars'] as num?)?.toInt() ?? 0,
      },
      reviews: [
        for (final item in (json['reviews'] as List? ?? const []))
          if (item is Map<String, dynamic>)
            ReceivedReview(
              id: item['id']?.toString() ?? '',
              rating: (item['rating'] as num?)?.toInt() ?? 0,
              comment: item['review']?.toString().trim() ?? '',
              createdAt: DateTime.tryParse(
                item['created_at']?.toString() ?? '',
              )?.toLocal(),
            ),
      ],
    );
  }
}

class ReviewService {
  ReviewService._();

  /// Reviews the signed-in user or talent received, with the summary.
  static Future<ReceivedReviews> getReceivedReviews() async {
    final data = _dataFrom(
      await ApiClient.get('/reviews/received'),
      tr('Failed to load the review', 'Gagal memuat ulasan'),
    );
    return data is Map<String, dynamic>
        ? ReceivedReviews.fromJson(data)
        : ReceivedReviews.empty;
  }

  /// The reviews a talent received, for their public profile. Anonymous.
  static Future<ReceivedReviews> getTalentReviews(
    String talentAccountId,
  ) async {
    final response = await ApiClient.get('/talents/$talentAccountId/reviews');
    final data = _dataFrom(
      response,
      tr('Failed to load talent reviews', 'Gagal memuat ulasan talent'),
    );
    Map<String, dynamic> meta = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['meta'] is Map) {
        meta = Map<String, dynamic>.from(decoded['meta'] as Map);
      }
    } on FormatException {
      // No summary: it is worked out from the list below.
    }
    return talentReviewsFromJson(data, meta);
  }

  /// Builds the summary from the list, so the stars always match the
  /// reviews shown.
  static ReceivedReviews talentReviewsFromJson(
    Object? data,
    Map<String, dynamic> meta,
  ) {
    final reviews = [
      for (final item in (data as List? ?? const []))
        if (item is Map<String, dynamic>)
          ReceivedReview(
            id: item['id']?.toString() ?? '',
            rating: (item['rating'] as num?)?.toInt() ?? 0,
            comment: item['review']?.toString().trim() ?? '',
            createdAt: DateTime.tryParse(
              item['created_at']?.toString() ?? '',
            )?.toLocal(),
          ),
    ];
    final breakdown = {for (var stars = 1; stars <= 5; stars++) stars: 0};
    for (final review in reviews) {
      if (breakdown.containsKey(review.rating)) {
        breakdown[review.rating] = breakdown[review.rating]! + 1;
      }
    }
    final total = reviews.fold<int>(0, (sum, review) => sum + review.rating);
    final average = reviews.isEmpty
        ? (num.tryParse(meta['average_rating']?.toString() ?? '') ?? 0)
              .toDouble()
        : total / reviews.length;
    return ReceivedReviews(
      averageRating: double.parse(average.toStringAsFixed(1)),
      reviewCount: reviews.length,
      breakdown: breakdown,
      reviews: reviews,
    );
  }

  static Future<List<ReadyToReview>> getReadyToReview() async {
    final data = _dataFrom(
      await ApiClient.get('/reviews/ready'),
      tr('Failed to load the review list', 'Gagal memuat daftar ulasan'),
    );
    return [
      for (final item in (data as List? ?? const []))
        if (item is Map<String, dynamic>) ReadyToReview.fromJson(item),
    ];
  }

  /// A user reviews a talent, for one finished session.
  static Future<void> reviewTalent(
    String talentAccountId, {
    required int rating,
    String comment = '',
    String sessionId = '',
    String sessionType = '',
  }) => _post(
    '/talents/$talentAccountId/reviews',
    reviewBody(rating, comment, sessionId, sessionType),
  );

  /// A talent reviews a user, for one finished session.
  static Future<void> reviewUser(
    String userAccountId, {
    required int rating,
    String comment = '',
    String sessionId = '',
    String sessionType = '',
  }) => _post(
    '/users/$userAccountId/reviews',
    reviewBody(rating, comment, sessionId, sessionType),
  );

  /// The review request body. Without a session, the backend takes the
  /// newest unreviewed one.
  static Map<String, dynamic> reviewBody(
    int rating,
    String comment,
    String sessionId,
    String sessionType,
  ) => {
    'rating': rating,
    if (comment.trim().isNotEmpty) 'review': comment.trim(),
    if (sessionId.isNotEmpty) 'session_id': sessionId,
    if (sessionId.isNotEmpty && sessionType.isNotEmpty)
      'session_type': sessionType,
  };

  static Future<void> _post(String path, Map<String, dynamic> body) async {
    _dataFrom(
      await ApiClient.postJson(
        path,
        body: body,
        // postJson sends no token unless asked; reviews need the login.
        authorized: true,
      ),
      tr('Failed to send the review', 'Gagal mengirim ulasan'),
    );
  }

  static dynamic _dataFrom(http.Response response, String fallback) {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }

    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return decoded['data'];
    }

    final message = decoded is Map<String, dynamic> ? decoded['message'] : null;
    if (message is String && message.isNotEmpty) {
      throw AuthServiceException(message);
    }
    if (message is List && message.isNotEmpty) {
      throw AuthServiceException(message.join('\n'));
    }
    throw AuthServiceException(fallback);
  }
}
