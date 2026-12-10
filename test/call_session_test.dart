import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kongja/core/auth/auth_session.dart';
import 'package:kongja/core/services/api_client.dart';
import 'package:kongja/core/services/auth_service.dart';
import 'package:kongja/core/services/telephone_session_service.dart';
import 'package:kongja/screens/shared/session_billing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> room({
  String status = 'confirmed',
  String callStatus = 'ended',
  int remaining = 1800,
  DateTime? deadline,
  DateTime? ringExpiresAt,
  DateTime? sessionEndsAt,
  String coinStatus = 'held',
  int coinsHeld = 300,
  int? packagePrice = 300,
  bool underReview = false,
  String closedReason = '',
  Map<String, bool> permissions = const {},
}) => {
  'id': 'room-1',
  'status': status,
  'channel_type': 'telephone',
  'user': {'account_id': 'user-a', 'display_name': 'A', 'avatar_url': null},
  'talent': {'account_id': 'talent-b', 'display_name': 'B', 'avatar_url': null},
  'call_session': {
    'status': callStatus,
    'allocated_duration_seconds': 3600,
    'remaining_duration_seconds': remaining,
    'valid_until': '2030-01-02T00:00:00.000Z',
    'deadline_at': deadline?.toUtc().toIso8601String(),
    'ring_expires_at': ringExpiresAt?.toUtc().toIso8601String(),
    'session_ends_at': sessionEndsAt?.toUtc().toIso8601String(),
    'closed_reason': closedReason.isEmpty ? null : closedReason,
  },
  'billing': {
    'coin_status': coinStatus,
    'coin_amount': coinsHeld,
    'coins_held': coinsHeld,
    'package_coin_amount': packagePrice,
    'package_duration_seconds': 3600,
    'is_under_review': underReview,
    'report_reason': null,
    'report_decision': null,
  },
  'permissions': {
    'can_ring': false,
    'can_accept': false,
    'can_reject': false,
    'can_end': false,
    'can_end_transaction': false,
    'can_extend': false,
    'can_report': false,
    ...permissions,
  },
  'livekit': {'enabled': false},
};

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    AuthSession.instance.saveLogin(
      const LoginResult(role: 'user', accessToken: 't', accountId: 'user-a'),
    );
    ApiClient.invalidateCache('/sessions/room-1');
  });

  Future<T> withServer<T>(
    http.Response Function(http.Request request) respond,
    Future<T> Function() body,
  ) => http.runWithClient(
    body,
    () => MockClient((request) async => respond(request)),
  );

  http.Response ok(Object data) =>
      http.Response(jsonEncode({'success': true, 'data': data}), 200);

  Future<TelephoneSessionDetail> load(Map<String, dynamic> data) => withServer(
    (_) => ok(data),
    () =>
        TelephoneSessionService.getSessionDetail('room-1', forceRefresh: true),
  );

  test('reads held coins, the package price and the new permissions', () async {
    final session = await load(
      room(permissions: {'can_extend': true, 'can_report': true}),
    );

    expect(session.billing.coinStatus, 'held');
    expect(session.billing.coinsHeld, 300);
    expect(session.billing.packageCoinAmount, 300);
    expect(session.billing.packageDurationSeconds, 3600);
    expect(session.canExtend, isTrue);
    expect(session.canReport, isTrue);
    expect(session.canReject, isFalse);

    final unpriced = await load(room(packagePrice: null));
    expect(unpriced.billing.packageCoinAmount, isNull);
  });

  test(
    'extend sends the price the user saw, and report sends the reason',
    () async {
      final sent = <String, Map<String, dynamic>>{};
      await withServer(
        (request) {
          if (request.method == 'POST') {
            sent[request.url.path] = jsonDecode(request.body);
          }
          return ok(room());
        },
        () async {
          await TelephoneSessionService.extend(
            'room-1',
            expectedCoinAmount: 300,
          );
          await TelephoneSessionService.report(
            'room-1',
            reason: 'talent_not_answering',
            details: '  ',
          );
        },
      );

      expect(sent['/api/v1/sessions/room-1/extend'], {
        'expected_coin_amount': 300,
      });
      // Blank details are left out instead of being sent as an empty string.
      expect(sent['/api/v1/sessions/room-1/report'], {
        'reason': 'talent_not_answering',
      });
    },
  );

  test('a refused action shows the server message', () async {
    await expectLater(
      withServer(
        (_) => http.Response(
          jsonEncode({
            'message': 'The price has changed. Please check it and try again',
          }),
          409,
        ),
        () => TelephoneSessionService.extend('room-1', expectedCoinAmount: 1),
      ),
      throwsA(
        isA<AuthServiceException>().having(
          (error) => error.message,
          'message',
          contains('price has changed'),
        ),
      ),
    );
  });

  test('older sessions only run down while connected', () async {
    final now = DateTime(2030, 1, 1, 12);
    final paused = await load(room(remaining: 1800));
    expect(liveRemainingSeconds(paused, now: now), 1800);

    final connected = await load(
      room(
        callStatus: 'ongoing',
        deadline: now.add(const Duration(minutes: 4)),
      ),
    );
    expect(liveRemainingSeconds(connected, now: now), 240);
  });

  test('the paid hour runs on the clock, also between calls', () async {
    final now = DateTime(2030, 1, 1, 12);
    final between = await load(
      room(
        callStatus: 'ended',
        remaining: 3600,
        sessionEndsAt: now.add(const Duration(minutes: 20)),
      ),
    );
    expect(liveRemainingSeconds(between, now: now), 20 * 60);
    expect(
      liveRemainingSeconds(between, now: now.add(const Duration(hours: 1))),
      0,
    );
  });

  test('a declined first call ends the order; a later one does not', () async {
    final firstDeclined = await load(
      room(
        status: 'cancelled',
        callStatus: 'rejected',
        closedReason: 'rejected',
      ),
    );
    expect(
      sessionStatusLabel(firstDeclined, isUser: true),
      'Talent menolak panggilan. Pesan lagi untuk menelepon',
    );
    final firstMissed = await load(
      room(status: 'cancelled', callStatus: 'missed', closedReason: 'missed'),
    );
    expect(
      sessionStatusLabel(firstMissed, isUser: true),
      'Tidak dijawab. Pesan lagi untuk menelepon',
    );
    final neverCalled = await load(
      room(status: 'cancelled', callStatus: 'idle', closedReason: 'unused'),
    );
    expect(
      sessionStatusLabel(neverCalled, isUser: true),
      'Tidak ada panggilan dalam 10 menit. Pesan lagi untuk menelepon',
    );
    expect(
      sessionStatusLabel(neverCalled, isUser: false),
      'Ditutup, pengguna tidak menelepon',
    );
    final laterDeclined = await load(room(callStatus: 'rejected'));
    expect(
      sessionStatusLabel(laterDeclined, isUser: true),
      'Talent menolak panggilan. Kamu bisa menelepon lagi',
    );
  });

  test('offers one more package only in the last 10 minutes', () async {
    final now = DateTime(2030, 1, 1, 12);
    Future<TelephoneSessionDetail> withMinutesLeft(
      int minutes, {
      bool canExtend = true,
      int? price = 300,
    }) => load(
      room(
        callStatus: 'ongoing',
        deadline: now.add(Duration(minutes: minutes)),
        packagePrice: price,
        permissions: {'can_extend': canExtend},
      ),
    );

    expect(shouldOfferExtension(await withMinutesLeft(11), now: now), isFalse);
    expect(shouldOfferExtension(await withMinutesLeft(10), now: now), isTrue);
    expect(shouldOfferExtension(await withMinutesLeft(4), now: now), isTrue);
    expect(
      shouldOfferExtension(
        await withMinutesLeft(4, canExtend: false),
        now: now,
      ),
      isFalse,
    );
    expect(
      shouldOfferExtension(await withMinutesLeft(4, price: null), now: now),
      isFalse,
    );
  });

  test('status labels follow the call and who is looking', () async {
    final now = DateTime(2030, 1, 1, 12);
    final ringing = await load(
      room(
        status: 'pending',
        callStatus: 'ringing',
        ringExpiresAt: now.add(const Duration(seconds: 30)),
      ),
    );
    expect(sessionStatusLabel(ringing, isUser: true, now: now), 'Memanggil...');
    expect(
      sessionStatusLabel(ringing, isUser: false, now: now),
      'Panggilan masuk',
    );
    expect(
      sessionStatusLabel(
        ringing,
        isUser: true,
        now: now.add(const Duration(minutes: 1)),
      ),
      'Tidak dijawab',
    );

    final exhausted = await load(
      room(status: 'completed', closedReason: 'quota_exhausted'),
    );
    expect(sessionStatusLabel(exhausted, isUser: true), 'Waktu paket habis');

    final reported = await load(room(underReview: true));
    expect(sessionStatusLabel(reported, isUser: true), 'Sedang ditinjau admin');
  });

  Future<void> pumpPanel(
    WidgetTester tester,
    TelephoneSessionDetail session, {
    required bool isUser,
    List<String>? tapped,
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: SessionBillingPanel(
            session: session,
            isUser: isUser,
            isSubmitting: false,
            onExtend: () => tapped?.add('extend'),
            onFinish: () => tapped?.add('finish'),
            onReport: () => tapped?.add('report'),
          ),
        ),
      ),
    );
  }

  testWidgets('the user sees held coins and the session actions', (
    tester,
  ) async {
    final session = await tester.runAsync(
      () => load(
        room(
          permissions: {
            'can_extend': true,
            'can_end_transaction': true,
            'can_report': true,
          },
        ),
      ),
    );
    final tapped = <String>[];
    await pumpPanel(tester, session!, isUser: true, tapped: tapped);

    expect(find.textContaining('Koin ditahan: 300'), findsOneWidget);
    await tester.tap(find.text('Tambah paket'));
    await tester.tap(find.text('Selesai transaksi'));
    await tester.tap(find.text('Laporkan masalah'));
    expect(tapped, ['extend', 'finish', 'report']);
  });

  testWidgets('the user sees the price before the first call', (tester) async {
    final session = await tester.runAsync(
      () => load(
        room(
          status: 'pending',
          callStatus: 'idle',
          coinStatus: 'none',
          coinsHeld: 0,
        ),
      ),
    );
    await pumpPanel(tester, session!, isUser: true);

    expect(find.textContaining('Paket 60 menit: 300 koin'), findsOneWidget);
    expect(find.textContaining('Kalau tidak diangkat'), findsOneWidget);
  });

  testWidgets('the talent sees pending earnings and no user actions', (
    tester,
  ) async {
    AuthSession.instance.saveLogin(
      const LoginResult(
        role: 'talent',
        accessToken: 't',
        accountId: 'talent-b',
      ),
    );
    final session = await tester.runAsync(
      () => load(
        room(
          permissions: {
            'can_extend': true,
            'can_end_transaction': true,
            'can_report': true,
          },
        ),
      ),
    );
    await pumpPanel(tester, session!, isUser: false);

    expect(
      find.textContaining('Pendapatan tertunda: 300 koin'),
      findsOneWidget,
    );
    expect(find.text('Selesai transaksi'), findsNothing);
    expect(find.text('Tambah paket'), findsNothing);
  });

  testWidgets('a report needs a reason, and details for "other"', (
    tester,
  ) async {
    final reports = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSessionReportDialog(
              context,
              onSubmit: (reason, details) async =>
                  reports.add('$reason:$details'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kirim laporan'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih alasan'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lainnya').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kirim laporan'));
    await tester.pumpAndSettle();
    expect(reports, isEmpty);

    await tester.enterText(find.byType(TextFormField), 'Tidak ada suara');
    await tester.tap(find.text('Kirim laporan'));
    await tester.pumpAndSettle();
    expect(reports, ['other:Tidak ada suara']);
    expect(find.text('Laporkan masalah'), findsNothing);
  });

  test('finds a package with time left with this talent only', () {
    final now = DateTime(2030, 1, 1, 12);
    TelephoneSessionListItem item({
      String id = 'room-1',
      String talent = 'talent-b',
      String status = 'confirmed',
      int remaining = 1800,
      DateTime? validUntil,
    }) => TelephoneSessionListItem(
      roomId: id,
      counterpartName: 'B',
      counterpartAvatarUrl: '',
      counterpartAccountId: talent,
      counterpartCountryCode: '',
      status: status,
      callStatus: 'ended',
      remainingDurationSeconds: remaining,
      validUntil: validUntil ?? now.add(const Duration(hours: 3)),
      closedReason: '',
      updatedAt: now,
    );

    expect(findOpenPackage([item()], 'talent-b', now: now)?.roomId, 'room-1');
    // Another talent, never answered, used up, expired or finished: none.
    expect(
      findOpenPackage([item(talent: 'talent-c')], 'talent-b', now: now),
      isNull,
    );
    expect(
      findOpenPackage([item(status: 'pending')], 'talent-b', now: now),
      isNull,
    );
    expect(findOpenPackage([item(remaining: 0)], 'talent-b', now: now), isNull);
    expect(
      findOpenPackage(
        [item(validUntil: now.subtract(const Duration(minutes: 1)))],
        'talent-b',
        now: now,
      ),
      isNull,
    );
    expect(
      findOpenPackage([item(status: 'completed')], 'talent-b', now: now),
      isNull,
    );
  });

  testWidgets('asks to continue or finish the open package', (tester) async {
    final session = TelephoneSessionListItem(
      roomId: 'room-1',
      counterpartName: 'B',
      counterpartAvatarUrl: '',
      counterpartAccountId: 'talent-b',
      counterpartCountryCode: '',
      status: 'confirmed',
      callStatus: 'ended',
      remainingDurationSeconds: 1750,
      validUntil: null,
      closedReason: '',
      updatedAt: null,
    );
    OpenPackageChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await askAboutOpenPackage(
              context,
              session: session,
              isVideo: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sisa 30 menit sesi telepon'), findsOneWidget);

    await tester.tap(find.text('Lanjutkan sesi'));
    await tester.pumpAndSettle();
    expect(choice, OpenPackageChoice.continueSession);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Akhiri & mulai baru'));
    await tester.pumpAndSettle();
    expect(choice, OpenPackageChoice.endAndStartNew);
  });
}
