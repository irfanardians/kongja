import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/core/services/meet_booking_service.dart';
import 'package:kongja/screens/shared/meet_booking_detail.dart';
import 'package:kongja/screens/shared/report_problem_dialog.dart';
import 'package:kongja/shared/demo_schedule_store.dart';
import 'package:kongja/shared/meet_local_marks.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> booking({
  String status = 'pending',
  DateTime? completeFrom,
  DateTime? autoCompleteAt,
  bool isUnderReview = false,
}) => {
  'id': 'booking-1',
  'user': {'account_id': 'user-a', 'display_name': 'A', 'avatar_url': null},
  'talent': {'account_id': 'talent-b', 'display_name': 'B', 'avatar_url': null},
  'date': '2030-01-10',
  'start_hour': 12,
  'duration_hours': 3,
  'event_type': 'Casual Event',
  'meeting_address': 'Senopati',
  'landmark': 'Lobby',
  'coin_amount': 300,
  'cancel_reason': null,
  'complete_from': (completeFrom ?? DateTime.utc(2030, 1, 10, 5))
      .toIso8601String(),
  'auto_complete_at': (autoCompleteAt ?? DateTime.utc(2030, 1, 12, 17))
      .toIso8601String(),
  'is_under_review': isUnderReview,
  'status': status,
  'created_at': '2029-12-01T10:00:00.000Z',
};

void main() {
  final date = DateTime(2030, 1, 10);

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    AuthSession.instance.saveLogin(
      const LoginResult(role: 'user', accessToken: 't', accountId: 'user-a'),
    );
    demoScheduleStore.clear();
    meetLocalMarks.reset();
  });

  Future<void> withServer(
    http.Response Function(http.Request request) respond,
    Future<void> Function() body,
  ) => http.runWithClient(
    body,
    () => MockClient((request) async => respond(request)),
  );

  http.Response ok(Object data) =>
      http.Response(jsonEncode({'success': true, 'data': data}), 200);

  test('loaded bookings block the talent date and overlapping hours', () async {
    await withServer((_) => ok([booking()]), demoScheduleStore.refresh);

    bool conflict(int start, int hours) => demoScheduleStore.hasTimeConflict(
      date: date,
      startHour: start,
      durationHours: hours,
    );
    expect(conflict(10, 3), isTrue);
    expect(conflict(14, 3), isTrue);
    expect(conflict(15, 3), isFalse);

    bool booked(String talent) => demoScheduleStore.hasActiveBookingOnDate(
      talentAccountId: talent,
      date: date,
    );
    expect(booked('talent-b'), isTrue);
    expect(booked('talent-z'), isFalse);
  });

  test('cancelling frees the time', () async {
    await withServer(
      (request) => request.method == 'PATCH'
          ? ok(booking(status: 'cancelled'))
          : ok([booking()]),
      () async {
        await demoScheduleStore.refresh();
        await demoScheduleStore.changeStatus(
          'booking-1',
          DemoMeetRequestStatus.cancelled,
        );
      },
    );
    expect(
      demoScheduleStore.hasTimeConflict(
        date: date,
        startHour: 12,
        durationHours: 3,
      ),
      isFalse,
    );
  });

  test(
    'finishing follows the server deadline; a meetup has no cancel',
    () async {
      final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      final future = DateTime.now().toUtc().add(const Duration(minutes: 1));

      Future<bool> canFinish(Map<String, dynamic> json) async {
        await withServer((_) => ok([json]), demoScheduleStore.refresh);
        return demoScheduleStore.value.single.canUserComplete;
      }

      expect(
        await canFinish(booking(status: 'accepted', completeFrom: future)),
        isFalse,
      );
      expect(
        await canFinish(booking(status: 'accepted', completeFrom: past)),
        isTrue,
      );
      expect(await canFinish(booking(completeFrom: past)), isFalse);
    },
  );

  test('reads the meetup chat window and dress fields', () async {
    final json = booking(status: 'accepted')
      ..addAll({
        'dress_style': 'semi_formal',
        'dress_color': 'Hitam',
        'dress_code': 'tidak ada',
        'chat_room_id': 'room-9',
        'chat_opens_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 5))
            .toIso8601String(),
        'chat_closes_at': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      });
    await withServer((_) => ok([json]), demoScheduleStore.refresh);
    final request = demoScheduleStore.value.single;
    expect(request.dressStyle, 'semi_formal');
    expect(dressStyleLabel(request.dressStyle), isNotEmpty);
    expect(request.dressColor, 'Hitam');
    expect(request.chatRoomId, 'room-9');
    expect(request.isChatOpen, isTrue);
    expect(request.isChatUpcoming, isFalse);
  });

  test('completing keeps the date locked and reloads balances', () async {
    final before = demoScheduleStore.coinChanges.value;
    await withServer(
      (request) => request.method == 'PATCH'
          ? ok(booking(status: 'completed'))
          : ok([booking(status: 'accepted')]),
      () async {
        await demoScheduleStore.refresh();
        await demoScheduleStore.changeStatus(
          'booking-1',
          DemoMeetRequestStatus.completed,
        );
      },
    );
    expect(
      demoScheduleStore.hasActiveBookingOnDate(
        talentAccountId: 'talent-b',
        date: date,
      ),
      isTrue,
    );
    expect(demoScheduleStore.coinChanges.value, before + 1);
  });

  test('reporting from the answer, no-show only after the start', () async {
    final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    final future = DateTime.now().toUtc().add(const Duration(minutes: 1));
    final notStarted = DateTime.now().toUtc().add(const Duration(hours: 30));

    Future<DemoMeetRequest> load(Map<String, dynamic> json) async {
      await withServer((_) => ok([json]), demoScheduleStore.refresh);
      return demoScheduleStore.value.single;
    }

    // Accepted, not started: a report is possible, a no-show is not yet.
    var request = await load(
      booking(status: 'accepted', completeFrom: notStarted),
    );
    expect((request.canReport, request.canUserComplete), (true, false));
    expect(
      request.reportReasonsFor(isUser: true),
      isNot(contains(BookingReportReason.talentNoShow)),
    );
    expect(
      request.reportReasonsFor(isUser: true),
      contains(BookingReportReason.sexualHarassment),
    );

    // Started: the no-show reason of each side appears.
    request = await load(booking(status: 'accepted', completeFrom: future));
    expect((request.canReport, request.canUserComplete), (true, false));
    expect(
      request.reportReasonsFor(isUser: true),
      contains(BookingReportReason.talentNoShow),
    );
    expect(
      request.reportReasonsFor(isUser: false),
      contains(BookingReportReason.userNoShow),
    );

    request = await load(booking(status: 'accepted', completeFrom: past));
    expect((request.canReport, request.canUserComplete), (true, true));

    // Closed at 00:00, and one report per side.
    request = await load(
      booking(status: 'accepted', completeFrom: past, autoCompleteAt: past),
    );
    expect(request.canReport, isFalse);
    request = await load({
      ...booking(status: 'accepted', completeFrom: past),
      'my_report': {'reason': 'talent_no_show'},
    });
    expect(request.canReport, isFalse);

    // Pending: nothing to report yet.
    request = await load(booking(completeFrom: past));
    expect(request.canReport, isFalse);
  });

  testWidgets('the report dialog sends the reason from its dropdown', (
    tester,
  ) async {
    final sent = <Map<String, dynamic>>[];
    await withServer(
      (request) {
        if (request.method == 'GET') {
          // Started, so "the talent did not come" can be chosen.
          return ok([
            booking(
              status: 'accepted',
              completeFrom: DateTime.now().toUtc().add(
                const Duration(hours: 1),
              ),
            ),
          ]);
        }
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return ok(booking(status: 'accepted', isUnderReview: true));
      },
      () async {
        await demoScheduleStore.refresh();
        await tester.pumpWidget(
          MaterialApp(
            home: ReportProblemDialog(request: demoScheduleStore.value.single),
          ),
        );

        // Nothing is sent until a reason is chosen.
        await tester.tap(find.text('Kirim laporan'));
        await tester.pumpAndSettle();
        expect(find.text('Pilih masalahnya dulu'), findsOneWidget);

        Future<void> choose(String label) async {
          await tester.tap(
            find.byType(DropdownButtonFormField<BookingReportReason>),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        // "Lainnya" needs an explanation.
        await choose('Lainnya');
        await tester.tap(find.text('Kirim laporan'));
        await tester.pumpAndSettle();
        expect(find.text('Jelaskan masalahnya'), findsOneWidget);
        expect(sent, isEmpty);

        await choose('Talent tidak datang');
        await tester.tap(find.text('Kirim laporan'));
        await tester.pumpAndSettle();
      },
    );

    expect(sent, [
      {'reason': 'talent_no_show'},
    ]);
    expect(demoScheduleStore.value.single.isUnderReview, isTrue);
  });

  testWidgets('every submitted booking is listed and opens its details', (
    tester,
  ) async {
    final today = {
      ...booking(status: 'pending'),
      'id': 'booking-a',
      'talent': {
        'account_id': 'talent-a',
        'display_name': 'Talent A',
        'avatar_url': null,
      },
      'maps_url': 'https://maps.example/a',
      'dress_code': 'Kasual rapi',
      'expires_at': DateTime.now()
          .add(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
    };
    final tomorrow = {
      ...booking(status: 'accepted'),
      'id': 'booking-b',
      'talent': {
        'account_id': 'talent-b',
        'display_name': 'Talent B',
        'avatar_url': null,
      },
      'date': '2030-01-11',
      'meeting_address': 'Kemang',
    };
    await withServer((_) => ok([today, tomorrow]), () async {
      await tester.pumpWidget(const MaterialApp(home: MeetBookingListScreen()));
      await tester.pumpAndSettle();

      // Both talents are listed, with whether each has answered.
      expect(find.text('Talent A'), findsOneWidget);
      expect(find.text('Talent B'), findsOneWidget);
      expect(find.textContaining('Talent belum menjawab'), findsOneWidget);
      expect(find.text('Talent sudah menerima jadwal ini.'), findsOneWidget);

      await tester.tap(find.text('Talent A'));
      await tester.pumpAndSettle();

      expect(find.text('Detail Jadwal'), findsOneWidget);
      expect(find.text('Senopati'), findsOneWidget);
      expect(find.text('Lobby'), findsOneWidget);
      expect(find.text('Kasual rapi'), findsOneWidget);
      expect(find.text('https://maps.example/a'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Batas jawaban talent'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Batas jawaban talent'), findsOneWidget);
    });
  });

  testWidgets('the talent answers a request on the details from the push', (
    tester,
  ) async {
    AuthSession.instance.saveLogin(
      const LoginResult(
        role: 'talent',
        accessToken: 't',
        accountId: 'talent-b',
      ),
    );
    Map<String, dynamic>? sent;
    await withServer(
      (request) {
        if (request.method == 'PATCH') {
          expect(request.url.path, endsWith('/bookings/booking-1/status'));
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return ok(booking(status: 'accepted'));
        }
        return ok([booking()]);
      },
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: MeetBookingDetailScreen(bookingId: 'booking-1'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('meet-accept-booking-1')), findsOneWidget);
        expect(find.byKey(const Key('meet-decline-booking-1')), findsOneWidget);

        await tester.tap(find.byKey(const Key('meet-accept-booking-1')));
        await tester.pumpAndSettle();

        // Opening it is seeing it: the bell stops counting it.
        expect(meetLocalMarks.isSeen('booking-1'), isTrue);
        expect(sent, {'status': 'accepted'});
        expect(
          demoScheduleStore.value.single.status,
          DemoMeetRequestStatus.accepted,
        );
        // Answered: the buttons are gone.
        expect(find.byKey(const Key('meet-accept-booking-1')), findsNothing);
      },
    );
  });

  testWidgets('the user sees no answer buttons on their own request', (
    tester,
  ) async {
    await withServer((_) => ok([booking()]), () async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MeetBookingDetailScreen(bookingId: 'booking-1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meet-accept-booking-1')), findsNothing);
    });
  });

  testWidgets('the user reads a rejection on its details, once per change', (
    tester,
  ) async {
    await withServer((_) => ok([booking(status: 'rejected')]), () async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MeetBookingDetailScreen(bookingId: 'booking-1'),
        ),
      );
      await tester.pumpAndSettle();
    });
    expect(meetLocalMarks.isSeen('booking-1:rejected'), isTrue);
    // A later change of the same booking is news again.
    expect(meetLocalMarks.isSeen('booking-1:cancelled'), isFalse);
  });

  test('prices are read by duration', () async {
    late Map<int, int> prices;
    await withServer(
      (_) => ok([
        {'duration_hours': 3, 'coin_amount': 300},
        {'duration_hours': 4, 'coin_amount': 400},
      ]),
      () async => prices = await MeetBookingService.getMeetPrices('talent-b'),
    );
    expect(prices, {3: 300, 4: 400});
  });

  test('dates booked by other users are locked', () async {
    await withServer(
      (_) => ok(['2030-01-10']),
      () => demoScheduleStore.loadBookedDates('talent-b'),
    );
    expect(
      demoScheduleStore.isDateLockedForHost(
        hostName: 'B',
        talentAccountId: 'talent-b',
        date: date,
      ),
      isTrue,
    );
  });

  test('create sends the API fields and shows the server message', () async {
    late Map<String, dynamic> sent;
    await withServer(
      (request) {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"message":"Already booked"}', 409);
      },
      () => expectLater(
        MeetBookingService.create(
          talentAccountId: 'talent-b',
          date: date,
          startHour: 12,
          durationHours: 3,
          expectedCoinAmount: 300,
          eventType: 'Casual Event',
          meetingAddress: 'Senopati',
          landmark: 'Lobby',
          dressStyle: 'casual',
          dressColor: 'Putih',
          dressCode: 'tidak ada',
          mapsUrl: 'https://maps.app.goo.gl/abc',
        ),
        throwsA(
          isA<AuthServiceException>().having(
            (error) => error.message,
            'message',
            'Already booked',
          ),
        ),
      ),
    );
    expect(sent, {
      'talent_account_id': 'talent-b',
      'date': '2030-01-10',
      'start_hour': 12,
      'duration_hours': 3,
      'expected_coin_amount': 300,
      'event_type': 'Casual Event',
      'meeting_address': 'Senopati',
      'landmark': 'Lobby',
      'dress_style': 'casual',
      'dress_color': 'Putih',
      'dress_code': 'tidak ada',
      'maps_url': 'https://maps.app.goo.gl/abc',
    });
  });

  test('a meetup starts at least 6 hours after booking (WIB)', () {
    // 10:00 WIB = 03:00 UTC.
    final now = DateTime.utc(2030, 1, 10, 3);
    expect(isMeetStartBookable(date, 15, now: now), isFalse);
    expect(isMeetStartBookable(date, 16, now: now), isTrue);
    expect(isMeetStartBookable(DateTime(2030, 1, 11), 0, now: now), isTrue);
  });

  test('the maps link is required and must be a full link', () {
    expect(meetMapsLinkProblem(''), isNotNull);
    expect(meetMapsLinkProblem('Senopati'), isNotNull);
    expect(meetMapsLinkProblem('https://maps.app.goo.gl/abc'), isNull);
    expect(meetDressStyles, ['casual', 'semi_formal', 'formal']);
  });

  test('cancelling is open until 24 hours before the start', () async {
    Future<DemoMeetRequest> load(Map<String, dynamic> json) async {
      await withServer((_) => ok([json]), demoScheduleStore.refresh);
      return demoScheduleStore.value.single;
    }

    final later = DateTime.now().toUtc().add(const Duration(hours: 2));
    final earlier = DateTime.now().toUtc().subtract(const Duration(minutes: 1));

    // A request without an answer: only the user withdraws it.
    var request = await load(booking());
    expect(request.canCancel(isUser: true), isTrue);
    expect(request.canCancel(isUser: false), isFalse);

    request = await load({
      ...booking(status: 'accepted'),
      'cancel_until': later.toIso8601String(),
    });
    expect(request.canCancel(isUser: true), isTrue);
    expect(request.canCancel(isUser: false), isTrue);

    request = await load({
      ...booking(status: 'accepted'),
      'cancel_until': earlier.toIso8601String(),
    });
    expect(request.canCancel(isUser: true), isFalse);
    expect(request.canCancel(isUser: false), isFalse);

    request = await load({
      ...booking(status: 'accepted', isUnderReview: true),
      'cancel_until': later.toIso8601String(),
    });
    expect(request.canCancel(isUser: true), isFalse);
  });
}
