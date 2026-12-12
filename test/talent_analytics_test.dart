import 'package:kongja/screens/shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/talent_analytics_service.dart';
import 'package:kongja/screens/talent/talent_analytics_widgets.dart';

Map<String, dynamic> _json() {
  final today = DateTime(2026, 12, 8);
  List<Map<String, dynamic>> days(int count) => [
    for (var index = 0; index < count; index++)
      {
        'date': today
            .subtract(Duration(days: count - 1 - index))
            .toIso8601String()
            .substring(0, 10),
        'coins': index == count - 1 ? 300 : (index == 0 ? 200 : 0),
      },
  ];
  return {
    'earnings': {'week': days(7), 'month': days(30)},
    'tier': {
      'current_level': 'bronze',
      'member_days': 3,
      'coins_last_30_days': 500,
      'requirements': [
        {
          'level': 'silver',
          'decided': true,
          'reached': false,
          'met': false,
          'member_days': 7,
          'coins_last_30_days': 1000,
        },
        {
          'level': 'gold',
          'decided': false,
          'reached': false,
          'met': false,
          'member_days': null,
          'coins_last_30_days': null,
        },
      ],
    },
  };
}

void main() {
  test('reads coins per day and the tier conditions', () {
    final analytics = TalentAnalytics.fromJson(_json());
    expect(analytics.week, hasLength(7));
    expect(analytics.month, hasLength(30));
    expect(analytics.week.last.date, DateTime(2026, 12, 8));
    expect(analytics.weekTotal, 500);
    expect(analytics.monthTotal, 500);
    expect(analytics.requirements.first.memberDays, 7);
    expect(analytics.requirements.last.decided, isFalse);
  });

  test('formats coins and picks a clean axis top', () {
    expect(formatCoins(0), '0');
    expect(formatCoins(1000), '1.000');
    expect(formatCoins(1234567), '1.234.567');
    expect(niceAxisTop(0), 100);
    expect(niceAxisTop(300), 500);
    expect(niceAxisTop(1000), 1000);
    expect(niceAxisTop(1001), 2000);
    expect(formatEarningDay(DateTime(2026, 12, 8)), 'Sel, 8 Des');
  });

  testWidgets('switches between 7 and 30 days and shows a tapped day', (
    tester,
  ) async {
    final analytics = TalentAnalytics.fromJson(_json());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                TalentEarningsChart(analytics: analytics),
                TalentTierProgress(analytics: analytics),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Total 7 hari terakhir'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is CoinText && w.data == '🪙 500'),
      findsOneWidget,
    );
    expect(find.text('Sel'), findsOneWidget); // Today, 8 Dec 2026.

    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Sel, 8 Des: 300 koin',
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sel, 8 Des'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is CoinText && w.data == '🪙 300'),
      findsOneWidget,
    );

    await tester.tap(find.text('30 Hari'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Total 30 hari terakhir'), findsOneWidget);
    expect(find.text('8'), findsOneWidget); // Today's date under its bar.

    // Silver: either condition, with progress; Gold not decided yet.
    expect(find.text('Jadi anggota minimal 7 hari'), findsOneWidget);
    expect(find.text('3 / 7 hari'), findsOneWidget);
    expect(find.text('Terima 1.000 koin dalam 30 hari'), findsOneWidget);
    expect(find.text('500 / 1.000 koin'), findsOneWidget);
    expect(find.text('atau'), findsOneWidget);
    expect(find.text('Syarat segera diumumkan'), findsOneWidget);
  });

  testWidgets(
    'shows whatever conditions the server sends, and the stay minimum',
    (tester) async {
      final json = _json();
      final tier = json['tier'] as Map<String, dynamic>;
      tier['current_level'] = 'silver';
      tier['keep'] = {
        'level': 'silver',
        'label': 'Terima minimal 600 koin dalam 30 hari',
        'current': 500,
        'target': 600,
        'unit': 'koin',
        'met': false,
      };
      tier['requirements'] = [
        {
          'level': 'gold',
          'decided': true,
          'reached': false,
          'met': false,
          'match': 'all',
          'member_days': null,
          'coins_last_30_days': 10000,
          'note': 'Dinilai tiap hari jam 00:00 WIB',
          'conditions': [
            {
              'key': 'coins_last_30_days',
              'label': 'Terima 10.000 koin dalam 30 hari',
              'current': 500,
              'target': 10000,
              'unit': 'koin',
              'met': false,
            },
            {
              'key': 'min_rating',
              'label': 'Rating minimal 4.5',
              'current': 4.8,
              'target': 4.5,
              'unit': '★',
              'met': true,
            },
            {
              'key': 'something_new',
              'label': 'Syarat baru dari server',
              'current': 1,
              'target': 2,
              'unit': 'x',
              'met': false,
            },
          ],
        },
      ];
      final analytics = TalentAnalytics.fromJson(json);
      expect(analytics.keep?.target, 600);
      expect(analytics.requirements.single.matchAll, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TalentTierProgress(analytics: analytics),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('talent-tier-keep')), findsOneWidget);
      expect(find.text('Syarat bertahan di Silver'), findsOneWidget);
      expect(find.text('500 / 600 koin'), findsOneWidget);
      expect(find.text('Terima 10.000 koin dalam 30 hari'), findsOneWidget);
      expect(find.text('4.8 / 4.5 ★'), findsOneWidget);
      expect(find.text('Syarat baru dari server'), findsOneWidget);
      expect(find.text('dan'), findsNWidgets(2));
      expect(find.text('atau'), findsNothing);
      expect(find.text('Dinilai tiap hari jam 00:00 WIB'), findsOneWidget);
    },
  );

  test('reads the rating and finds a tier by name', () {
    final analytics = TalentAnalytics.fromJson({
      'tier': {
        'current_level': 'bronze',
        'rating': 4.75,
        'review_count': 12,
        'requirements': [
          {'level': 'silver', 'decided': true, 'conditions': []},
          {'level': 'diamond', 'decided': false, 'conditions': []},
        ],
      },
    });
    expect(analytics.rating, 4.75);
    expect(analytics.reviewCount, 12);
    expect(analytics.requirementFor('Silver')?.decided, isTrue);
    expect(analytics.requirementFor('diamond')?.decided, isFalse);
    expect(analytics.requirementFor('bronze'), isNull);
  });

  test('reads every finished-session count of the profile', () {
    final stats = TalentLifetimeStats.fromJson({
      'total_earnings': 1200,
      'total_hours': 9.5,
      'total_chats': 3,
      'total_calls': 2,
      'total_video_calls': 1,
      'total_meetups': 1,
      'times_booked': 7,
    });
    expect(
      [
        stats.totalChats,
        stats.totalCalls,
        stats.totalVideoCalls,
        stats.totalMeetups,
        stats.timesBooked,
      ],
      [3, 2, 1, 1, 7],
    );
    // An older server without the new counts shows zero, not an error.
    expect(TalentLifetimeStats.fromJson({'total_chats': 3}).totalMeetups, 0);
  });
}
