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
  DateTime? cancelBefore,
  DateTime? cancelUntil,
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
  'cancel_before': (cancelBefore ?? DateTime.utc(2030, 1, 9, 17))
      .toIso8601String(),
  // Cancelling is allowed until the 12:00 WIB start.
  'cancel_until': (cancelUntil ?? DateTime.utc(2030, 1, 10, 5))
      .toIso8601String(),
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

  test('cancel and complete follow the server deadlines', () async {
    final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    final future = DateTime.now().toUtc().add(const Duration(minutes: 1));

    Future<(bool, bool)> actions(Map<String, dynamic> json) async {
      await withServer((_) => ok([json]), demoScheduleStore.refresh);
      final request = demoScheduleStore.value.single;
      return (request.canUserCancel, request.canUserComplete);
    }

    // Refundable, then a late cancel before the start, then after the
    // start, then once the booked hours are over.
    expect(await actions(booking(status: 'accepted', cancelBefore: future)), (
      true,
      false,
    ));
    expect(
      await actions(
        booking(status: 'accepted', cancelBefore: past, completeFrom: future),
      ),
      (true, false),
    );
    expect(
      await actions(
        booking(
          status: 'accepted',
          cancelBefore: past,
          cancelUntil: past,
          completeFrom: future,
        ),
      ),
      (false, false),
    );
    expect(
      await actions(
        booking(
          status: 'accepted',
          cancelBefore: past,
          cancelUntil: past,
          completeFrom: past,
        ),
      ),
      (false, true),
    );
    // A request without an answer can always be withdrawn.
    expect(await actions(booking(cancelBefore: past, completeFrom: past)), (
      true,
      false,
    ));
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

  test(
    'reporting from the start, Selesai from the end, both until 00:00',
    () async {
      final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      final future = DateTime.now().toUtc().add(const Duration(minutes: 1));
      final notStarted = DateTime.now().toUtc().add(const Duration(hours: 30));

      Future<(bool, bool)> actions(Map<String, dynamic> json) async {
        await withServer((_) => ok([json]), demoScheduleStore.refresh);
        final request = demoScheduleStore.value.single;
        return (request.canUserReport, request.canUserComplete);
      }

      expect(
        await actions(booking(status: 'accepted', completeFrom: notStarted)),
        (false, false),
      );
      // Started, but the booked hours are not over: report yes, Selesai not yet.
      expect(await actions(booking(status: 'accepted', completeFrom: future)), (
        true,
        false,
      ));
      expect(await actions(booking(status: 'accepted', completeFrom: past)), (
        true,
        true,
      ));
      expect(
        await actions(
          booking(status: 'accepted', completeFrom: past, autoCompleteAt: past),
        ),
        (false, true),
      );
      expect(
        await actions(
          booking(status: 'accepted', completeFrom: past, isUnderReview: true),
        ),
        (false, false),
      );
    },
  );

  testWidgets('the report dialog sends the reason from its dropdown', (
    tester,
  ) async {
    final sent = <Map<String, dynamic>>[];
    await withServer(
      (request) {
        if (request.method == 'GET') {
          return ok([booking(status: 'accepted')]);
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
    });
  });
}
