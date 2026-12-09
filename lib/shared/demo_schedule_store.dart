import 'dart:async';

import 'package:flutter/material.dart';

import '../core/auth/auth_session.dart';
import '../core/services/api_client.dart';
import '../core/services/chat_service.dart';
import '../core/services/meet_booking_service.dart';

enum DemoMeetRequestStatus { pending, accepted, rejected, cancelled, completed }

/// Lateness is left out on purpose: users rate it in their review.
enum BookingReportReason {
  talentNoShow('talent_no_show', 'Talent tidak datang'),
  talentLeftEarly('talent_left_early', 'Talent pulang sebelum waktunya'),
  notAsProfile('not_as_profile', 'Talent tidak sesuai profil'),
  unsafeBehavior('unsafe_behavior', 'Perilaku tidak pantas / tidak aman'),
  other('other', 'Lainnya');

  const BookingReportReason(this.code, this.label);

  /// The value used by the API.
  final String code;
  final String label;
}

class DemoMeetRequest {
  const DemoMeetRequest({
    required this.id,
    required this.userAccountId,
    required this.userName,
    required this.userAvatar,
    required this.talentAccountId,
    required this.hostName,
    required this.eventType,
    required this.meetingAddress,
    required this.landmark,
    required this.date,
    required this.startHour,
    required this.durationHours,
    required this.coins,
    required this.cancelReason,
    required this.cancelBefore,
    required this.completeFrom,
    required this.autoCompleteAt,
    required this.isUnderReview,
    required this.status,
    required this.requestedAt,
  });

  final String id;
  final String userAccountId;
  final String userName;
  final String userAvatar;
  final String talentAccountId;
  final String hostName;
  final String eventType;
  final String meetingAddress;
  final String landmark;
  final DateTime date;
  final int startHour;
  final int durationHours;

  /// Price set by the server.
  final int coins;

  /// Why it was cancelled: by the `user`, by the `talent`, `expired` when nobody
  /// answered, or `report` when an admin refunded a reported booking.
  final String? cancelReason;

  /// Deadlines from the server, so they do not depend on the phone's time zone.
  final DateTime cancelBefore;
  final DateTime completeFrom;
  final DateTime autoCompleteAt;

  /// The user reported a problem, and the coins are held until an admin decides.
  final bool isUnderReview;
  final DemoMeetRequestStatus status;
  final DateTime requestedAt;

  /// Still waiting for something to happen.
  bool get isOpen =>
      status == DemoMeetRequestStatus.pending ||
      status == DemoMeetRequestStatus.accepted;

  /// Takes up the talent's date and the user's time. Completed bookings count
  /// too, because finishing early does not free the date.
  bool get occupiesSchedule =>
      isOpen || status == DemoMeetRequestStatus.completed;

  /// An accepted booking can be cancelled by either side up to H-1.
  bool get canCancelAccepted =>
      status == DemoMeetRequestStatus.accepted &&
      DateTime.now().isBefore(cancelBefore);

  bool get canUserCancel =>
      status == DemoMeetRequestStatus.pending || canCancelAccepted;

  /// The user or the talent can tap Selesai once the booked hours are over
  /// (14:00 for 10:00-14:00), until it is paid automatically at 00:00.
  bool get canComplete =>
      status == DemoMeetRequestStatus.accepted &&
      !isUnderReview &&
      !DateTime.now().isBefore(completeFrom);

  bool get canUserComplete => canComplete;

  /// From the start time until the automatic payment at 00:00 the next day.
  bool get canUserReport =>
      status == DemoMeetRequestStatus.accepted &&
      !isUnderReview &&
      !DateTime.now().isBefore(
        completeFrom.subtract(Duration(hours: durationHours)),
      ) &&
      DateTime.now().isBefore(autoCompleteAt);

  String get coinsLabel => '🪙 $coins coins';

  int get endHour => startHour + durationHours;

  String get dateLabel => formatDemoDate(date);

  String get startTimeLabel => formatDemoHour(startHour);

  String get endTimeLabel => formatDemoHour(endHour);

  String get durationLabel => '$durationHours hours';

  String get requestedAtLabel => formatDemoRelativeTime(requestedAt);

  String get statusLabel {
    switch (status) {
      case DemoMeetRequestStatus.pending:
        return 'Submitted';
      case DemoMeetRequestStatus.accepted:
        return 'Accepted';
      case DemoMeetRequestStatus.rejected:
        return 'Rejected';
      case DemoMeetRequestStatus.cancelled:
        return 'Cancelled';
      case DemoMeetRequestStatus.completed:
        return 'Completed';
    }
  }

  String get statusDescription {
    switch (status) {
      case DemoMeetRequestStatus.pending:
        return 'Waiting for talent confirmation. Cancelled automatically after 24 hours.';
      case DemoMeetRequestStatus.accepted:
        return isUnderReview
            ? 'Under review. Coins stay on hold until an admin decides.'
            : 'Talent accepted your schedule request.';
      case DemoMeetRequestStatus.rejected:
        return 'Talent rejected this schedule request. Coins were returned.';
      case DemoMeetRequestStatus.cancelled:
        return switch (cancelReason) {
          'expired' =>
            'The talent did not answer within 24 hours. Coins were returned.',
          'report' => 'Cancelled after an admin review. Coins were returned.',
          'talent' => 'Cancelled by the talent. Coins were returned.',
          _ => 'This booking was cancelled. Coins were returned.',
        };
      case DemoMeetRequestStatus.completed:
        return 'This schedule has been completed.';
    }
  }

  bool get isUserNotificationVisible =>
      status == DemoMeetRequestStatus.accepted ||
      status == DemoMeetRequestStatus.rejected;
}

class DemoScheduleNotification {
  const DemoScheduleNotification({
    required this.request,
    required this.title,
    required this.body,
    required this.isPositive,
  });

  final DemoMeetRequest request;
  final String title;
  final String body;
  final bool isPositive;
}

class DemoScheduleStore extends ValueNotifier<List<DemoMeetRequest>> {
  DemoScheduleStore() : super(const []) {
    ChatService.realtime.notificationActivityStream.listen((activity) {
      final type = activity['type'].toString();
      if (type == 'wallet_updated') {
        // The server committed a balance change: read it again.
        ApiClient.invalidateCache('/wallets/user');
        coinChanges.value++;
      } else if (type.startsWith('meet_booking_')) {
        coinChanges.value++;
        unawaited(refresh().catchError((_) {}));
      }
    });
  }

  /// Changes whenever a booking may have moved coins, to reload the balance.
  final ValueNotifier<int> coinChanges = ValueNotifier(0);

  final Map<String, List<DateTime>> _talentHolidayDates = {};
  final Map<String, List<DateTime>> _backendUnavailableDatesByAccountId = {};
  final Map<String, List<DateTime>> _bookedDatesByAccountId = {};

  /// Loads the bookings of the signed-in account from the backend.
  Future<void> refresh() async {
    final accountId = AuthSession.instance.accountId;
    final bookings = await MeetBookingService.getMyBookings();
    // Ignore the answer if someone else signed in while it was loading.
    if (accountId == AuthSession.instance.accountId) {
      value = bookings;
    }
  }

  Future<void> loadBookedDates(String talentAccountId) async {
    _bookedDatesByAccountId[talentAccountId] =
        await MeetBookingService.getBookedDates(talentAccountId);
    notifyListeners();
  }

  Future<void> changeStatus(String id, DemoMeetRequestStatus status) async {
    _replace(await MeetBookingService.updateStatus(id, status));
    coinChanges.value++;
  }

  Future<void> report(
    String id, {
    required BookingReportReason reason,
    required String details,
  }) async {
    _replace(
      await MeetBookingService.report(id, reason: reason, details: details),
    );
  }

  void _replace(DemoMeetRequest updated) {
    value = [
      for (final request in value) request.id == updated.id ? updated : request,
    ];
  }

  /// Removes one account's data so the next account never sees it.
  void clear() {
    _talentHolidayDates.clear();
    _backendUnavailableDatesByAccountId.clear();
    _bookedDatesByAccountId.clear();
    value = const [];
  }

  void addRequest(DemoMeetRequest request) {
    value = [request, ...value.where((item) => item.id != request.id)];
    coinChanges.value++;
  }

  /// Whether the signed-in user already has a booking that overlaps this time.
  bool hasTimeConflict({
    required DateTime date,
    required int startHour,
    required int durationHours,
  }) {
    final userAccountId = AuthSession.instance.accountId;
    return value.any(
      (request) =>
          request.userAccountId == userAccountId &&
          request.occupiesSchedule &&
          isSameDemoDate(request.date, date) &&
          startHour < request.endHour &&
          request.startHour < startHour + durationHours,
    );
  }

  List<DemoMeetRequest> requestsForHost(String hostName) {
    return value.where((request) => request.hostName == hostName).toList();
  }

  List<DemoMeetRequest> requestsForUser(String userName) {
    return value.where((request) => request.userName == userName).toList();
  }

  List<DemoScheduleNotification> get notifications {
    return value
        .where((request) => request.isUserNotificationVisible)
        .map((request) {
          final accepted = request.status == DemoMeetRequestStatus.accepted;
          return DemoScheduleNotification(
            request: request,
            title: accepted
                ? 'Your schedule was accepted'
                : 'Your schedule was rejected',
            body: accepted
                ? '${request.hostName} accepted ${request.eventType} on ${request.dateLabel} at ${request.startTimeLabel}.'
                : '${request.hostName} rejected ${request.eventType} on ${request.dateLabel} at ${request.startTimeLabel}.',
            isPositive: accepted,
          );
        })
        .toList(growable: false);
  }

  bool canOpenEventChat({
    required String userName,
    required String hostName,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    return requestsForUser(userName).any((request) {
      if (request.hostName != hostName ||
          request.status != DemoMeetRequestStatus.accepted) {
        return false;
      }

      final eventDate = normalizeDemoDate(request.date);
      final startWindow = eventDate.subtract(const Duration(days: 3));
      final endWindow = eventDate.add(const Duration(days: 1, hours: 23));
      return !currentTime.isBefore(startWindow) &&
          !currentTime.isAfter(endWindow);
    });
  }

  DemoMeetRequest? latestAcceptedRequestForUserHost({
    required String userName,
    required String hostName,
  }) {
    final matches =
        requestsForUser(userName)
            .where(
              (request) =>
                  request.hostName == hostName &&
                  request.status == DemoMeetRequestStatus.accepted,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return matches.isEmpty ? null : matches.first;
  }

  bool canHostOpenEventChat({
    required String hostName,
    required String userName,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    return requestsForHost(hostName).any((request) {
      if (request.userName != userName ||
          request.status != DemoMeetRequestStatus.accepted) {
        return false;
      }

      final eventDate = normalizeDemoDate(request.date);
      final startWindow = eventDate.subtract(const Duration(days: 3));
      final endWindow = eventDate.add(const Duration(days: 1, hours: 23));
      return !currentTime.isBefore(startWindow) &&
          !currentTime.isAfter(endWindow);
    });
  }

  DemoMeetRequest? latestAcceptedRequestForHostUser({
    required String hostName,
    required String userName,
  }) {
    final matches =
        requestsForHost(hostName)
            .where(
              (request) =>
                  request.userName == userName &&
                  request.status == DemoMeetRequestStatus.accepted,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return matches.isEmpty ? null : matches.first;
  }

  List<DateTime> holidayDatesForHost(
    String hostName, {
    String talentAccountId = '',
  }) {
    final merged = <DateTime>[
      ...(_talentHolidayDates[hostName] ?? const <DateTime>[]),
      ...backendUnavailableDatesForTalent(talentAccountId),
    ];

    final unique = <DateTime>[];
    for (final date in merged) {
      if (!unique.any((item) => isSameDemoDate(item, date))) {
        unique.add(normalizeDemoDate(date));
      }
    }

    unique.sort((a, b) => a.compareTo(b));
    return List<DateTime>.unmodifiable(unique);
  }

  bool isTalentHoliday({
    required String hostName,
    required DateTime date,
    String talentAccountId = '',
  }) {
    return holidayDatesForHost(
      hostName,
      talentAccountId: talentAccountId,
    ).any((holiday) => isSameDemoDate(holiday, date));
  }

  bool hasActiveBookingOnDate({
    required String talentAccountId,
    required DateTime date,
  }) {
    final bookedDates = _bookedDatesByAccountId[talentAccountId] ?? const [];
    return bookedDates.any((booked) => isSameDemoDate(booked, date)) ||
        value.any(
          (request) =>
              request.talentAccountId == talentAccountId &&
              request.occupiesSchedule &&
              isSameDemoDate(request.date, date),
        );
  }

  bool isDateLockedForHost({
    required String hostName,
    required DateTime date,
    String talentAccountId = '',
  }) {
    return isTalentHoliday(
          hostName: hostName,
          date: date,
          talentAccountId: talentAccountId,
        ) ||
        hasActiveBookingOnDate(talentAccountId: talentAccountId, date: date);
  }

  bool canToggleHolidayDate({
    required String talentAccountId,
    required DateTime date,
  }) {
    return !hasActiveBookingOnDate(
      talentAccountId: talentAccountId,
      date: date,
    );
  }

  void toggleHolidayDate({required String hostName, required DateTime date}) {
    final normalizedDate = normalizeDemoDate(date);
    final dates = List<DateTime>.from(
      _talentHolidayDates[hostName] ?? const [],
    );
    final existingIndex = dates.indexWhere(
      (holiday) => isSameDemoDate(holiday, normalizedDate),
    );

    if (existingIndex >= 0) {
      dates.removeAt(existingIndex);
    } else {
      dates.add(normalizedDate);
    }

    _talentHolidayDates[hostName] = dates;
    notifyListeners();
  }

  List<DateTime> backendUnavailableDatesForTalent(String talentAccountId) {
    final normalizedAccountId = talentAccountId.trim();
    if (normalizedAccountId.isEmpty) {
      return const <DateTime>[];
    }

    final dates =
        _backendUnavailableDatesByAccountId[normalizedAccountId] ??
        const <DateTime>[];
    return List<DateTime>.unmodifiable(dates);
  }

  bool isBackendUnavailableDate({
    required String talentAccountId,
    required DateTime date,
  }) {
    return backendUnavailableDatesForTalent(
      talentAccountId,
    ).any((item) => isSameDemoDate(item, date));
  }

  void setBackendUnavailableDates({
    required String talentAccountId,
    required List<DateTime> dates,
  }) {
    final normalizedAccountId = talentAccountId.trim();
    if (normalizedAccountId.isEmpty) {
      return;
    }

    final unique = <DateTime>[];
    for (final date in dates) {
      final normalizedDate = normalizeDemoDate(date);
      if (!unique.any((item) => isSameDemoDate(item, normalizedDate))) {
        unique.add(normalizedDate);
      }
    }
    unique.sort((a, b) => a.compareTo(b));

    _backendUnavailableDatesByAccountId[normalizedAccountId] = unique;
    notifyListeners();
  }

  void updateBackendUnavailableDate({
    required String talentAccountId,
    required DateTime date,
    required bool unavailable,
  }) {
    final normalizedAccountId = talentAccountId.trim();
    if (normalizedAccountId.isEmpty) {
      return;
    }

    final normalizedDate = normalizeDemoDate(date);
    final dates = List<DateTime>.from(
      _backendUnavailableDatesByAccountId[normalizedAccountId] ?? const [],
    );
    final existingIndex = dates.indexWhere(
      (item) => isSameDemoDate(item, normalizedDate),
    );

    if (unavailable && existingIndex < 0) {
      dates.add(normalizedDate);
    }
    if (!unavailable && existingIndex >= 0) {
      dates.removeAt(existingIndex);
    }

    dates.sort((a, b) => a.compareTo(b));
    _backendUnavailableDatesByAccountId[normalizedAccountId] = dates;
    notifyListeners();
  }

  DateTime? firstAvailableDateForHost({
    required String hostName,
    required DateTime start,
    String talentAccountId = '',
    int maxDaysAhead = 90,
  }) {
    for (var offset = 0; offset <= maxDaysAhead; offset++) {
      final candidate = normalizeDemoDate(start.add(Duration(days: offset)));
      if (!isDateLockedForHost(
        hostName: hostName,
        date: candidate,
        talentAccountId: talentAccountId,
      )) {
        return candidate;
      }
    }
    return null;
  }
}

String formatDemoDate(DateTime date) {
  const monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${monthNames[date.month - 1]} ${date.day}, ${date.year}';
}

String formatDemoHour(int hour) {
  final normalizedHour = hour % 24;
  final period = normalizedHour >= 12 ? 'PM' : 'AM';
  final displayHour = normalizedHour == 0
      ? 12
      : (normalizedHour > 12 ? normalizedHour - 12 : normalizedHour);
  return '${displayHour.toString().padLeft(2, '0')}:00 $period';
}

String formatDemoRelativeTime(DateTime time) {
  final difference = DateTime.now().difference(time);
  if (difference.inMinutes < 1) {
    return 'just now';
  }
  if (difference.inHours < 1) {
    return '${difference.inMinutes} min ago';
  }
  if (difference.inDays < 1) {
    return '${difference.inHours} hr ago';
  }
  return '${difference.inDays} day ago';
}

final demoScheduleStore = DemoScheduleStore();

DateTime normalizeDemoDate(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

bool isSameDemoDate(DateTime left, DateTime right) {
  return left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;
}
