import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/api_client.dart';
import 'package:kongja/core/services/talent_agency_service.dart';
import 'package:kongja/screens/talent/talent_agency_screen.dart';

void main() {
  final invited = TalentAgencyState.fromJson({
    'data': {
      'current_agency': null,
      'invitations': [
        {
          'id': 'inv-1',
          'agency_name': 'Bintang Agency',
          'agency_city': 'Jakarta',
          'message': 'Yuk gabung',
          'expires_at': '2026-12-15T00:00:00.000Z',
        },
      ],
    },
  });
  final joined = TalentAgencyState.fromJson({
    'data': {
      'current_agency': {
        'account_id': 'a-1',
        'agency_name': 'Bintang Agency',
        'joined_at': '2026-12-08T00:00:00.000Z',
      },
      'invitations': [],
    },
  });

  testWidgets('accepting an invitation joins the agency', (tester) async {
    var state = invited;
    final accepted = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TalentAgencyScreen(
          loader: () async => state,
          actions: TalentAgencyActions(
            accept: (id) async {
              accepted.add(id);
              state = joined;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bintang Agency'), findsOneWidget);
    expect(find.text('"Yuk gabung"'), findsOneWidget);
    expect(
      find.text('Kamu talent pribadi dan belum tergabung di agensi.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Terima'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gabung'));
    await tester.pumpAndSettle();

    expect(accepted, ['inv-1']);
    expect(find.text('Ajukan keluar dari agensi'), findsOneWidget);
    expect(find.text('Terima'), findsNothing);
  });

  testWidgets('a failed answer shows the server message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TalentAgencyScreen(
          loader: () async => invited,
          actions: TalentAgencyActions(
            decline: (_) async => throw const ApiClientException(
              'Undangan ini sudah kedaluwarsa.',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tolak'));
    await tester.pumpAndSettle();
    expect(find.text('Undangan ini sudah kedaluwarsa.'), findsOneWidget);
  });

  test('errors become Indonesian messages', () {
    expect(
      TalentAgencyService.errorMessage(
        409,
        'Agency ini sudah penuh (maksimal 50 talent)',
      ),
      'Agency ini sudah penuh (maksimal 50 talent)',
    );
    expect(
      TalentAgencyService.errorMessage(404, 'Invitation was not found'),
      'Data tidak ditemukan. Mungkin sudah dibatalkan atau diputuskan.',
    );
  });

  testWidgets('leaving is a request the agency approves', (tester) async {
    var state = joined;
    var asked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TalentAgencyScreen(
          loader: () async => state,
          actions: TalentAgencyActions(
            requestLeave: ([message = '']) async {
              asked++;
              state = TalentAgencyState.fromJson({
                'data': {
                  'current_agency': {
                    'account_id': 'a-1',
                    'agency_name': 'Bintang Agency',
                  },
                  'invitations': [],
                  'pending_requests': [
                    {
                      'id': 'r-1',
                      'kind': 'leave',
                      'agency_name': 'Bintang Agency',
                    },
                  ],
                },
              });
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajukan keluar dari agensi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajukan keluar'));
    await tester.pumpAndSettle();

    expect(asked, 1);
    // Still a member until the agency agrees.
    expect(find.text('Bintang Agency'), findsOneWidget);
    expect(
      find.text('Permintaan keluar menunggu persetujuan agensi'),
      findsOneWidget,
    );
    expect(find.text('Ajukan keluar dari agensi'), findsNothing);
  });

  testWidgets('a referral code sends a join request', (tester) async {
    var state = const TalentAgencyState();
    final codes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TalentAgencyScreen(
          loader: () async => state,
          actions: TalentAgencyActions(
            requestJoin: (code) async {
              codes.add(code);
              state = TalentAgencyState.fromJson({
                'data': {
                  'current_agency': null,
                  'invitations': [],
                  'pending_requests': [
                    {
                      'id': 'r-2',
                      'kind': 'join',
                      'agency_name': 'Bintang Agency',
                    },
                  ],
                },
              });
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agency-referral-input')),
      ' 1234567890 ',
    );
    await tester.tap(find.text('Kirim'));
    await tester.pumpAndSettle();

    expect(codes, ['1234567890']);
    expect(find.text('Menunggu persetujuan Bintang Agency'), findsOneWidget);
  });

  testWidgets('a member cannot accept another invitation', (tester) async {
    final member = TalentAgencyState.fromJson({
      'data': {
        'current_agency': {'account_id': 'a-1', 'agency_name': 'Satu'},
        'invitations': [
          {'id': 'inv-9', 'agency_name': 'Dua'},
        ],
      },
    });
    await tester.pumpWidget(
      MaterialApp(home: TalentAgencyScreen(loader: () async => member)),
    );
    await tester.pumpAndSettle();
    final accept = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Terima'),
    );
    expect(accept.onPressed, isNull);
    expect(
      find.text(
        'Keluar dulu dari agensimu sekarang untuk menerima undangan ini.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a member sees the agency talents, no empty invitations', (
    tester,
  ) async {
    final state = TalentAgencyState.fromJson({
      'data': {
        'current_agency': {
          'account_id': 'a-1',
          'agency_name': 'Bintang Agency',
          'members': [
            {
              'account_id': 't-1',
              'stage_name': 'Clara',
              'avatar_url': null,
              'gender': 'female',
              'age': 24,
              'city': 'Jakarta',
              'level': 'silver',
              'average_rating': 4.75,
              'review_count': 12,
              'is_me': true,
            },
            {
              'account_id': 't-2',
              'stage_name': 'Nara',
              'gender': 'female',
              'age': null,
              'review_count': 0,
            },
          ],
        },
        'invitations': [],
      },
    });
    await tester.pumpWidget(
      MaterialApp(home: TalentAgencyScreen(loader: () async => state)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Talent di Bintang Agency (2)'), findsOneWidget);
    expect(find.text(' (kamu)'), findsOneWidget);
    expect(find.text('24 tahun · Jakarta'), findsOneWidget);
    expect(find.text('4.8 (12 ulasan)'), findsOneWidget);
    expect(find.text('Belum ada ulasan'), findsOneWidget);
    // Already a member: no "no invitations yet" card.
    expect(find.textContaining('Belum ada undangan'), findsNothing);

    await tester.longPress(
      find.byKey(const ValueKey('agency-member-photo-t-2')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agency-member-preview')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agency-member-preview')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agency-member-preview')), findsNothing);
  });
}
