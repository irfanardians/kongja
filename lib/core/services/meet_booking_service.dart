import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../shared/demo_schedule_store.dart';
import 'api_client.dart';
import 'auth_service.dart';
import '../l10n/app_language.dart';

class MeetBookingService {
  MeetBookingService._();

  /// Bookings of the signed-in user or talent.
  static Future<List<DemoMeetRequest>> getMyBookings() async {
    final data = _dataFrom(
      await ApiClient.get('/bookings'),
      tr('Failed to load bookings', 'Gagal memuat pemesanan'),
    );
    return (data as List)
        .cast<Map<String, dynamic>>()
        .map(_parse)
        .toList(growable: false);
  }

  static Future<List<DateTime>> getBookedDates(String talentAccountId) async {
    final data = _dataFrom(
      await ApiClient.get('/talent/$talentAccountId/booked-dates'),
      tr('Failed to load the talent\'s schedule', 'Gagal memuat jadwal talent'),
    );
    return (data as List)
        .map((date) => DateTime.parse(date as String))
        .toList(growable: false);
  }

  /// The price of each bookable duration: hours to coins.
  static Future<Map<int, int>> getMeetPrices(String talentAccountId) async {
    final data = _dataFrom(
      await ApiClient.get('/talent/$talentAccountId/meet-prices'),
      tr('Failed to load meetup prices', 'Gagal memuat harga pertemuan'),
    );
    return {
      for (final price in (data as List).cast<Map<String, dynamic>>())
        price['duration_hours'] as int: price['coin_amount'] as int,
    };
  }

  static Future<DemoMeetRequest> create({
    required String talentAccountId,
    required DateTime date,
    required int startHour,
    required int durationHours,
    required int expectedCoinAmount,
    required String eventType,
    required String meetingAddress,
    required String landmark,
    required String dressStyle,
    required String dressColor,
    required String dressCode,
    required String mapsUrl,
  }) async {
    final response = await ApiClient.postJson(
      '/bookings',
      body: {
        'talent_account_id': talentAccountId,
        'date': date.toIso8601String().substring(0, 10),
        'start_hour': startHour,
        'duration_hours': durationHours,
        'expected_coin_amount': expectedCoinAmount,
        'event_type': eventType,
        'meeting_address': meetingAddress,
        'landmark': landmark,
        'dress_style': dressStyle,
        'dress_color': dressColor,
        'dress_code': dressCode,
        'maps_url': mapsUrl,
      },
      authorized: true,
    );
    return _parse(
      _dataFrom(
            response,
            tr('Failed to send the booking', 'Gagal mengirim pemesanan'),
          )
          as Map<String, dynamic>,
    );
  }

  static Future<DemoMeetRequest> updateStatus(
    String bookingId,
    DemoMeetRequestStatus status, {
    String? reason,
    String note = '',
  }) async {
    final response = await ApiClient.patchJson(
      '/bookings/$bookingId/status',
      body: {
        'status': status.name,
        if (reason != null) 'reason': reason,
        if (note.isNotEmpty) 'note': note,
      },
      authorized: true,
    );
    return _parse(
      _dataFrom(
            response,
            tr('Failed to update the booking', 'Gagal mengubah pemesanan'),
          )
          as Map<String, dynamic>,
    );
  }

  /// The user or the talent reports a problem, with up to 2 photos and one
  /// video of at most 15 seconds as evidence.
  static Future<DemoMeetRequest> report(
    String bookingId, {
    required BookingReportReason reason,
    required String details,
    List<String> photoPaths = const [],
    String? videoPath,
  }) async {
    final hasFiles = photoPaths.isNotEmpty || videoPath != null;
    final response = hasFiles
        ? await ApiClient.postMultipartFiles(
            '/bookings/$bookingId/report',
            fields: {
              'reason': reason.code,
              if (details.isNotEmpty) 'details': details,
            },
            files: [
              for (final path in photoPaths) (field: 'photos', path: path),
              if (videoPath != null) (field: 'video', path: videoPath),
            ],
          )
        : await ApiClient.postJson(
            '/bookings/$bookingId/report',
            body: {
              'reason': reason.code,
              if (details.isNotEmpty) 'details': details,
            },
            authorized: true,
          );
    return _parse(
      _dataFrom(
            response,
            tr('Failed to send the report', 'Gagal mengirim laporan'),
          )
          as Map<String, dynamic>,
    );
  }

  static DemoMeetRequest _parse(Map<String, dynamic> json) {
    final user = json['user'] as Map<String, dynamic>;
    final talent = json['talent'] as Map<String, dynamic>;

    return DemoMeetRequest(
      id: json['id'] as String,
      userAccountId: user['account_id'] as String,
      userName: user['display_name'] as String,
      userAvatar: user['avatar_url'] as String? ?? '',
      talentAccountId: talent['account_id'] as String,
      hostName: talent['display_name'] as String,
      eventType: json['event_type'] as String,
      meetingAddress: json['meeting_address'] as String,
      landmark: json['landmark'] as String,
      dressCode: json['dress_code'] as String? ?? '',
      dressStyle: json['dress_style'] as String? ?? '',
      dressColor: json['dress_color'] as String? ?? '',
      mapsUrl: json['maps_url'] as String? ?? '',
      chatRoomId: json['chat_room_id'] as String?,
      chatOpensAt: DateTime.tryParse(json['chat_opens_at'] as String? ?? ''),
      chatClosesAt: DateTime.tryParse(json['chat_closes_at'] as String? ?? ''),
      cancelUntil: DateTime.tryParse(
        json['cancel_until'] as String? ?? '',
      )?.toLocal(),
      myReportReason: _reportReason(
        (json['my_report'] as Map<String, dynamic>?)?['reason'] ??
            json['report_reason'],
      ),
      declineReason: json['decline_reason'] as String?,
      declineNote: json['decline_note'] as String? ?? '',
      date: DateTime.parse(json['date'] as String),
      startHour: json['start_hour'] as int,
      durationHours: json['duration_hours'] as int,
      coins: json['coin_amount'] as int,
      cancelReason: json['cancel_reason'] as String?,
      completeFrom: DateTime.parse(json['complete_from'] as String),
      autoCompleteAt: DateTime.parse(json['auto_complete_at'] as String),
      isUnderReview: json['is_under_review'] as bool,
      status: DemoMeetRequestStatus.values.byName(json['status'] as String),
      requestedAt: DateTime.parse(json['created_at'] as String).toLocal(),
      answerBy: DateTime.tryParse(
        json['expires_at'] as String? ?? '',
      )?.toLocal(),
    );
  }

  static BookingReportReason? _reportReason(Object? code) {
    for (final reason in BookingReportReason.values) {
      if (reason.code == code) {
        return reason;
      }
    }
    return null;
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

    throwIfNotEnoughCoins(response.body);
    final message = decoded is Map<String, dynamic> ? decoded['message'] : null;
    if (message is String && message.isNotEmpty) {
      throw AuthServiceException(message);
    }
    if (message is List && message.isNotEmpty) {
      throw AuthServiceException(message.join('\n'));
    }
    throw AuthServiceException('$fallback (${response.statusCode}).');
  }
}
