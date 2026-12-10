import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'auth_service.dart';
import '../l10n/app_language.dart';

enum TalentAvailabilityStatus { available, unavailable }

class TalentAvailabilityService {
  TalentAvailabilityService._();

  static const Duration _cacheMaxAge = Duration(minutes: 3);

  static String _path(String talentAccountId) =>
      '/talent/$talentAccountId/availability';

  static Future<List<DateTime>> getUnavailableDatesForTalent(
    String talentAccountId, {
    bool forceRefresh = false,
  }) async {
    final trimmedAccountId = talentAccountId.trim();
    if (trimmedAccountId.isEmpty) {
      return const [];
    }

    try {
      final decoded = await ApiClient.getJson(
        _path(trimmedAccountId),
        useCache: true,
        forceRefresh: forceRefresh,
        maxAge: _cacheMaxAge,
      );
      return _extractUnavailableDates(decoded);
    } on ApiClientException catch (error) {
      throw AuthServiceException(error.message);
    }
  }

  static Future<void> updateAvailabilityDateStatus({
    required String talentAccountId,
    required DateTime date,
    required TalentAvailabilityStatus status,
  }) async {
    final trimmedAccountId = talentAccountId.trim();
    if (trimmedAccountId.isEmpty) {
      throw AuthServiceException(
        tr('Talent account ID not found.', 'ID akun talent tidak ditemukan.'),
      );
    }

    final path = _path(trimmedAccountId);
    final response = await ApiClient.patchJson(
      path,
      body: {'date': _formatDateOnly(date), 'status': status.name},
      authorized: true,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthServiceException(
        _extractMessage(
          response,
          fallbackPrefix: tr(
            'Failed to save talent availability',
            'Gagal menyimpan ketersediaan talent',
          ),
        ),
      );
    }

    ApiClient.invalidateCache(path);
  }

  static List<DateTime> _extractUnavailableDates(dynamic decoded) {
    final data = _extractData(decoded);
    final candidates = <dynamic>[];

    if (data is List) {
      candidates.addAll(data);
    } else if (data is Map<String, dynamic>) {
      candidates
        ..addAll(
          _extractListByKeys(data, const [
            'unavailable_dates',
            'holiday_dates',
            'closed_dates',
            'off_dates',
            'dates',
            'items',
            'data',
          ]),
        )
        ..add(data);
    }

    final dates = <DateTime>[];
    for (final item in candidates) {
      final parsedDate = _extractDate(item);
      if (parsedDate == null) {
        continue;
      }

      final status = _extractStatus(item);
      final isUnavailable =
          status.isEmpty ||
          status == 'unavailable' ||
          status == 'holiday' ||
          status == 'closed' ||
          status == 'offline' ||
          status == 'off';
      if (!isUnavailable) {
        continue;
      }

      final normalized = DateTime(
        parsedDate.year,
        parsedDate.month,
        parsedDate.day,
      );
      if (!dates.any(
        (item) =>
            item.year == normalized.year &&
            item.month == normalized.month &&
            item.day == normalized.day,
      )) {
        dates.add(normalized);
      }
    }

    dates.sort((a, b) => a.compareTo(b));
    return dates;
  }

  static dynamic _extractData(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      return decoded['data'] ?? decoded;
    }
    return decoded;
  }

  static List<dynamic> _extractListByKeys(
    Map<String, dynamic> map,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = map[key];
      if (value is List) {
        return value;
      }
    }
    return const [];
  }

  static DateTime? _extractDate(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value.trim());
    }

    if (value is Map<String, dynamic>) {
      final rawDate =
          (value['date'] ??
                  value['day'] ??
                  value['calendar_date'] ??
                  value['scheduled_date'])
              ?.toString();
      if (rawDate == null || rawDate.trim().isEmpty) {
        return null;
      }
      return DateTime.tryParse(rawDate.trim());
    }

    return null;
  }

  static String _extractStatus(dynamic value) {
    if (value is Map<String, dynamic>) {
      return (value['status'] ?? value['availability_status'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
    }
    return '';
  }

  static String _formatDateOnly(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    final year = normalized.year.toString().padLeft(4, '0');
    final month = normalized.month.toString().padLeft(2, '0');
    final day = normalized.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static String _extractMessage(
    http.Response? response, {
    required String fallbackPrefix,
  }) {
    if (response == null) {
      return '$fallbackPrefix.';
    }

    if (response.body.trim().isEmpty) {
      return tr(
        '$fallbackPrefix. The server returned status ${response.statusCode}.',
        '$fallbackPrefix. Server mengembalikan status ${response.statusCode}.',
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'] ?? decoded['error'];
        if (message is String && message.trim().isNotEmpty) {
          return message;
        }
      }
    } catch (_) {
      return response.body;
    }

    return tr(
      '$fallbackPrefix. The server returned status ${response.statusCode}.',
      '$fallbackPrefix. Server mengembalikan status ${response.statusCode}.',
    );
  }
}
