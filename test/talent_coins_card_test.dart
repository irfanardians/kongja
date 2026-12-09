import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/talent_analytics_service.dart';
import 'package:kongja/screens/talent/talent_analytics_widgets.dart';

Future<void> _pump(WidgetTester tester, TalentCoins coins) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: TalentCoinsCard(coins: coins)),
    ),
  ),
);

void main() {
  testWidgets('a personal talent sees only personal coins', (tester) async {
    await _pump(
      tester,
      TalentCoins.fromJson({
        'personal_balance': 400,
        'personal_last_30_days': 250,
        'agency_last_30_days': 0,
        'agency': null,
      }),
    );
    expect(find.byKey(const ValueKey('talent-personal-coins')), findsOneWidget);
    expect(find.byKey(const ValueKey('talent-agency-coins')), findsNothing);
  });

  testWidgets('a talent in an agency also sees what went to the agency', (
    tester,
  ) async {
    final coins = TalentCoins.fromJson({
      'personal_balance': 100,
      'personal_last_30_days': 0,
      'agency_last_30_days': 350,
      'agency': {'account_id': 'ag', 'agency_name': 'Agen Tiga'},
    });
    expect(coins.inAgency, isTrue);
    await _pump(tester, coins);
    expect(find.byKey(const ValueKey('talent-personal-coins')), findsOneWidget);
    expect(find.byKey(const ValueKey('talent-agency-coins')), findsOneWidget);
    expect(find.textContaining('Agen Tiga'), findsWidgets);
  });
}
