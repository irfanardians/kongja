import 'dart:async';

import 'package:flutter/material.dart';

import '../core/auth/auth_session.dart';
import '../core/services/api_client.dart';
import '../core/services/chat_service.dart';
import '../core/services/meet_booking_service.dart';
import '../screens/shared/decline_reason_dialog.dart';
import '../core/l10n/app_language.dart';

enum DemoMeetRequestStatus { pending, accepted, rejected, cancelled, completed }

/// Lateness is left out on purpose: users rate it in their review.
enum BookingReportReason {
  talentNoShow('talent_no_show'),
  talentLeftEarly('talent_left_early'),
  notAsProfile('not_as_profile'),
  userNoShow('user_no_show'),
  unsafeBehavior('unsafe_behavior'),
  sexualHarassment('sexual_harassment'),
  other('other');

  const BookingReportReason(this.code);

  /// The value used by the API.
  final String code;

  /// What the user may report, and what the talent may report.
  static const forUser = [
    talentNoShow,
    talentLeftEarly,
    notAsProfile,
    unsafeBehavior,
    sexualHarassment,
    other,
  ];
  static const forTalent = [
    userNoShow,
    unsafeBehavior,
    sexualHarassment,
    other,
  ];

  /// About the meetup itself: only once it has started. Safety problems can
  /// be reported as soon as the booking is accepted.
  bool get needsStart => const [
    talentNoShow,
    talentLeftEarly,
    notAsProfile,
    userNoShow,
  ].contains(this);

  String get label => switch (this) {
    talentNoShow => tr('The talent did not come', 'Talent tidak datang'),
    talentLeftEarly => tr(
      'The talent left too early',
      'Talent pulang sebelum waktunya',
    ),
    notAsProfile => tr(
      'The talent is not as in the profile',
      'Talent tidak sesuai profil',
    ),
    userNoShow => tr('The user did not come', 'User tidak datang'),
    unsafeBehavior => tr(
      'Inappropriate / unsafe behavior',
      'Perilaku tidak pantas / tidak aman',
    ),
    sexualHarassment => tr('Sexual harassment', 'Pelecehan seksual'),
    other => tr('Other', 'Lainnya'),
  };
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
    this.dressCode = '',
    this.dressStyle = '',
    this.dressColor = '',
    this.mapsUrl = '',
    this.chatRoomId,
    this.chatOpensAt,
    this.chatClosesAt,
    this.cancelUntil,
    this.myReportReason,
    this.declineReason,
    this.declineNote = '',
    required this.date,
    required this.startHour,
    required this.durationHours,
    required this.coins,
    required this.cancelReason,
    required this.completeFrom,
    required this.autoCompleteAt,
    required this.isUnderReview,
    required this.status,
    required this.requestedAt,
    this.answerBy,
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

  /// Dress code details ("Tidak ada": none).
  final String dressCode;

  /// casual, semi_formal or formal; empty on older bookings.
  final String dressStyle;

  /// The wished colour ("Tidak ada": any); empty on older bookings.
  final String dressColor;

  /// Link to the meeting point on a map (required for new bookings).
  final String mapsUrl;

  /// The meetup's own chat, made when the talent accepts: free, open from
  /// [chatOpensAt] (24 hours before, or at acceptance) to [chatClosesAt]
  /// (2 hours after the start).
  final String? chatRoomId;
  final DateTime? chatOpensAt;
  final DateTime? chatClosesAt;

  /// An accepted meetup can be cancelled by either side until this moment:
  /// 24 hours before the start (10:00 tomorrow → until 10:00 today).
  final DateTime? cancelUntil;

  /// This side's own report; the other side's reason is never shown.
  final BookingReportReason? myReportReason;

  /// Why the talent declined or cancelled (a code), and their own words.
  final String? declineReason;
  final String declineNote;
  final DateTime date;
  final int startHour;
  final int durationHours;

  /// Price set by the server.
  final int coins;

  /// Why it was cancelled: by the `user`, by the `talent`, `expired` when nobody
  /// answered, or `report` when an admin refunded a reported booking.
  final String? cancelReason;

  /// Deadlines from the server, so they do not depend on the phone's time zone.
  final DateTime completeFrom;
  final DateTime autoCompleteAt;

  /// The user reported a problem, and the coins are held until an admin decides.
  final bool isUnderReview;
  final DemoMeetRequestStatus status;
  final DateTime requestedAt;

  /// While pending: the talent must answer before this, or it is cancelled.
  final DateTime? answerBy;

  /// Still waiting for something to happen.
  bool get isOpen =>
      status == DemoMeetRequestStatus.pending ||
      status == DemoMeetRequestStatus.accepted;

  /// Takes up the talent's date and the user's time. Completed bookings count
  /// too, because finishing early does not free the date.
  bool get occupiesSchedule =>
      isOpen || status == DemoMeetRequestStatus.completed;

  /// When the meetup starts.
  DateTime get startsAt =>
      completeFrom.subtract(Duration(hours: durationHours));

  bool get hasStarted => !DateTime.now().isBefore(startsAt);

  /// The meetup chat can be used now.
  bool get isChatOpen {
    final opens = chatOpensAt;
    final closes = chatClosesAt;
    final now = DateTime.now();
    return chatRoomId != null &&
        opens != null &&
        closes != null &&
        !now.isBefore(opens) &&
        now.isBefore(closes);
  }

  /// The chat is made but opens later (more than 24 hours ahead).
  bool get isChatUpcoming {
    final opens = chatOpensAt;
    return chatRoomId != null &&
        opens != null &&
        DateTime.now().isBefore(opens);
  }

  /// The user or the talent can tap Selesai once the booked hours are over
  /// (14:00 for 10:00-14:00), until it is paid automatically at 00:00.
  bool get canComplete =>
      status == DemoMeetRequestStatus.accepted &&
      !isUnderReview &&
      !DateTime.now().isBefore(completeFrom);

  bool get canUserComplete => canComplete;

  /// The user withdraws a request not answered yet, or either side cancels
  /// an accepted meetup until [cancelUntil]. The coins go back in full.
  bool canCancel({required bool isUser}) {
    if (status == DemoMeetRequestStatus.pending) {
      return isUser;
    }
    final until = cancelUntil;
    return status == DemoMeetRequestStatus.accepted &&
        !isUnderReview &&
        until != null &&
        DateTime.now().isBefore(until);
  }

  /// Once accepted, until the automatic payment at 00:00 the day after; each
  /// side reports once. No-show reasons only once the meetup has started.
  bool get canReport =>
      status == DemoMeetRequestStatus.accepted &&
      myReportReason == null &&
      DateTime.now().isBefore(autoCompleteAt);

  bool get canUserReport => canReport;

  /// The reasons [isUser]'s side may give now.
  List<BookingReportReason> reportReasonsFor({required bool isUser}) => [
    for (final reason
        in isUser ? BookingReportReason.forUser : BookingReportReason.forTalent)
      if (!reason.needsStart || hasStarted) reason,
  ];

  String get coinsLabel => tr('🪙 $coins coins', '🪙 $coins koin');

  /// Without the coin symbol, for places that draw the coin image beside it.
  String get coinsAmountLabel => tr('$coins coins', '$coins koin');

  int get endHour => startHour + durationHours;

  String get dateLabel => formatDemoDate(date);

  String get startTimeLabel => formatDemoHour(startHour);

  String get endTimeLabel => formatDemoHour(endHour);

  String get durationLabel => tr('$durationHours hours', '$durationHours jam');

  String get requestedAtLabel => formatDemoRelativeTime(requestedAt);

  String get statusLabel {
    switch (status) {
      case DemoMeetRequestStatus.pending:
        return tr('Submitted', 'Terkirim');
      case DemoMeetRequestStatus.accepted:
        return tr('Accepted', 'Diterima');
      case DemoMeetRequestStatus.rejected:
        return tr('Rejected', 'Ditolak');
      case DemoMeetRequestStatus.cancelled:
        return tr('Cancelled', 'Dibatalkan');
      case DemoMeetRequestStatus.completed:
        return tr('Completed', 'Selesai');
    }
  }

  /// " Reason: …" for a talent's decline or cancel, or nothing.
  String get _declineText {
    final reason = declineReason;
    if (reason == null) {
      return '';
    }
    final label = talentDeclineReasons[reason] ?? reason;
    return tr(
      ' Reason: $label${declineNote.isEmpty ? '' : ' ($declineNote)'}.',
      ' Alasan: $label${declineNote.isEmpty ? '' : ' ($declineNote)'}.',
    );
  }

  String get statusDescription {
    switch (status) {
      case DemoMeetRequestStatus.pending:
        return tr(
          'Waiting for talent confirmation. Cancelled automatically if the talent does not answer within 10 minutes.',
          'Menunggu konfirmasi talent. Dibatalkan otomatis jika talent tidak menjawab dalam 10 menit.',
        );
      case DemoMeetRequestStatus.accepted:
        return isUnderReview
            ? tr(
                'Under review. Coins stay on hold until an admin decides.',
                'Sedang ditinjau. Koin tetap ditahan sampai admin memutuskan.',
              )
            : tr(
                'Accepted. A meetup cannot be cancelled; if something goes wrong, send a report. The meetup chat opens 24 hours before and closes 2 hours after the start.',
                'Diterima. Meetup tidak bisa dibatalkan; jika ada masalah, kirim laporan. Chat meetup terbuka 24 jam sebelum dan tutup 2 jam setelah jam mulai.',
              );
      case DemoMeetRequestStatus.rejected:
        return tr(
          'Talent rejected this schedule request.$_declineText Coins were returned.',
          'Talent menolak permintaan jadwal ini.$_declineText Koin sudah dikembalikan.',
        );
      case DemoMeetRequestStatus.cancelled:
        return switch (cancelReason) {
          'expired' => tr(
            'The talent did not answer within 10 minutes, so it was cancelled automatically. Coins were returned.',
            'Talent tidak menjawab dalam 10 menit, jadi dibatalkan otomatis. Koin sudah dikembalikan.',
          ),
          'report' => tr(
            'Cancelled after an admin review. Coins were returned.',
            'Dibatalkan setelah peninjauan admin. Koin sudah dikembalikan.',
          ),
          'talent' => tr(
            'Cancelled by the talent.$_declineText Coins were returned.',
            'Dibatalkan oleh talent.$_declineText Koin sudah dikembalikan.',
          ),
          'user_late' => tr(
            'Cancelled less than 2 hours before the start. The coins went to the talent.',
            'Dibatalkan kurang dari 2 jam sebelum mulai. Koin masuk ke talent.',
          ),
          _ => tr(
            'This booking was cancelled. Coins were returned.',
            'Pemesanan ini dibatalkan. Koin sudah dikembalikan.',
          ),
        };
      case DemoMeetRequestStatus.completed:
        return tr(
          'This schedule has been completed.',
          'Jadwal ini sudah selesai.',
        );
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

  Future<void> changeStatus(
    String id,
    DemoMeetRequestStatus status, {
    String? reason,
    String note = '',
  }) async {
    _replace(
      await MeetBookingService.updateStatus(
        id,
        status,
        reason: reason,
        note: note,
      ),
    );
    coinChanges.value++;
  }

  Future<void> report(
    String id, {
    required BookingReportReason reason,
    required String details,
    List<String> photoPaths = const [],
    String? videoPath,
  }) async {
    _replace(
      await MeetBookingService.report(
        id,
        reason: reason,
        details: details,
        photoPaths: photoPaths,
        videoPath: videoPath,
      ),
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
                ? tr('Your schedule was accepted', 'Jadwalmu diterima')
                : tr('Your schedule was rejected', 'Jadwalmu ditolak'),
            body: accepted
                ? tr(
                    '${request.hostName} accepted ${eventTypeLabel(request.eventType)} on ${request.dateLabel} at ${request.startTimeLabel}.',
                    '${request.hostName} menerima ${eventTypeLabel(request.eventType)} pada ${request.dateLabel} pukul ${request.startTimeLabel}.',
                  )
                : tr(
                    '${request.hostName} rejected ${eventTypeLabel(request.eventType)} on ${request.dateLabel} at ${request.startTimeLabel}.',
                    '${request.hostName} menolak ${eventTypeLabel(request.eventType)} pada ${request.dateLabel} pukul ${request.startTimeLabel}.',
                  ),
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

/// Meetup event types are stored by their Indonesian/English code; this is
/// the label in the app's language.
String eventTypeLabel(String type) => switch (type) {
  'Date' => tr('Date', 'Kencan'),
  'Kondangan' => tr('Wedding party', 'Kondangan'),
  'Acara Keluarga' => tr('Family event', 'Acara Keluarga'),
  'Reuni' => tr('Reunion', 'Reuni'),
  'Other' => tr('Other', 'Lainnya'),
  _ => type,
};

String formatDemoDate(DateTime date) {
  final monthNames = monthNamesShort;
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
    return tr('just now', 'baru saja');
  }
  if (difference.inHours < 1) {
    return tr(
      '${difference.inMinutes} min ago',
      '${difference.inMinutes} mnt lalu',
    );
  }
  if (difference.inDays < 1) {
    return tr('${difference.inHours} hr ago', '${difference.inHours} jam lalu');
  }
  return tr('${difference.inDays} day ago', '${difference.inDays} hari lalu');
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

/// Kinds of clothing a user can ask for, as the API names them.
const meetDressStyles = ['casual', 'semi_formal', 'formal'];

String dressStyleLabel(String style) => switch (style) {
  'casual' => tr('Casual', 'Kasual'),
  'semi_formal' => tr('Semi formal', 'Semi formal'),
  'formal' => tr('Formal', 'Formal'),
  _ => style,
};

/// A meetup is booked at least 6 hours before it starts. [hour] is in WIB,
/// the zone of every booking, whatever the phone's own zone.
bool isMeetStartBookable(DateTime date, int hour, {DateTime? now}) {
  final startsAt = DateTime.utc(
    date.year,
    date.month,
    date.day,
    hour,
  ).subtract(const Duration(hours: 7));
  return !startsAt.isBefore(
    (now ?? DateTime.now()).toUtc().add(const Duration(hours: 6)),
  );
}

/// Why [text] is not a usable map link, or null when it is.
String? meetMapsLinkProblem(String text) {
  final value = text.trim();
  if (value.isEmpty) {
    return tr(
      'The map location link is required.',
      'Link lokasi maps wajib diisi.',
    );
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    return tr(
      'The map link must be a full link starting with https://',
      'Link maps harus link lengkap, diawali https://',
    );
  }
  return null;
}
