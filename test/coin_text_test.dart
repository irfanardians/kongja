import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/shared/coin_text.dart';

void main() {
  testWidgets('draws the coin image in place of the coin symbol', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CoinText('Saldo: 🪙 250 koin (🪙 10)')),
      ),
    );
    expect(find.byType(CoinIcon), findsNWidgets(2));
    expect(find.textContaining('🪙', findRichText: true), findsNothing);
    expect(find.textContaining('250 koin', findRichText: true), findsOneWidget);
  });

  testWidgets('plain text stays a plain Text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CoinText('Tanpa koin'))),
    );
    expect(find.text('Tanpa koin'), findsOneWidget);
    expect(find.byType(CoinIcon), findsNothing);
  });
}
