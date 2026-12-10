import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/user/talent_host_mapper.dart';
import 'package:kongja/screens/user/user_ui_shared.dart';

void main() {
  DemoUserHost host({String gender = ''}) => DemoUserHost(
    id: 1,
    name: 'Sari',
    age: 24,
    city: 'Bandung',
    countryCode: '',
    description: 'Long biography text',
    imageUrl: '',
    pricePerMin: 30,
    tierLabel: '',
    rating: 0,
    reviewCount: 0,
    badges: const [],
    portfolio: const [],
    isOnline: true,
    location: 'Bandung, Indonesia',
    gender: gender,
  );

  Future<void> pump(WidgetTester tester, DemoUserHost value) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 180, child: UserHostCard(host: value)),
        ),
      ),
    );
  }

  testWidgets('card shows name, age and city but no price or bio', (
    tester,
  ) async {
    await pump(tester, host(gender: 'Female'));

    expect(find.text('Sari'), findsOneWidget);
    expect(find.text(', 24'), findsOneWidget);
    expect(find.text('Bandung'), findsOneWidget);
    expect(find.text('Long biography text'), findsNothing);
    expect(find.byIcon(Icons.monetization_on), findsNothing);
    expect(find.byIcon(Icons.female_rounded), findsOneWidget);
  });

  testWidgets('gender icon follows the value, case-insensitive', (
    tester,
  ) async {
    await pump(tester, host(gender: 'male'));
    expect(find.byIcon(Icons.male_rounded), findsOneWidget);

    await pump(tester, host(gender: 'Other'));
    expect(find.byIcon(Icons.male_rounded), findsNothing);
    expect(find.byIcon(Icons.female_rounded), findsNothing);
  });

  test('mapper reads age and gender from the server', () {
    final mapped = mapTalentToHost({
      'account_id': 'a1',
      'stage_name': 'Sari',
      'age': 24,
      'gender': 'Female',
    }, 0);
    expect(mapped.age, 24);
    expect(mapped.gender, 'Female');
  });

  test('the card shows 7 characters of the name, the preview 25', () {
    expect(UserHostCard.shortName('Nadia', 7), 'Nadia');
    expect(UserHostCard.shortName('Anastasia Putri', 7), 'Anastas…');
    expect(
      UserHostCard.shortName('Anastasia Putri Maharani Wijaya', 25),
      'Anastasia Putri Maharani…',
    );
  });

  testWidgets('a long press shows a bigger card with more of the name', (
    tester,
  ) async {
    var opened = 0;
    final long = DemoUserHost(
      id: 2,
      name: 'Anastasia Putri',
      age: 23,
      city: 'Jakarta',
      countryCode: '',
      description: '',
      imageUrl: '',
      pricePerMin: 0,
      tierLabel: '',
      rating: 0,
      reviewCount: 0,
      badges: const [],
      portfolio: const [],
      isOnline: true,
      location: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            child: UserHostCard(host: long, onTap: () => opened++),
          ),
        ),
      ),
    );
    expect(find.text('Anastas…'), findsOneWidget);
    expect(find.text(', 23'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);

    await tester.longPress(find.byType(UserHostCard));
    await tester.pumpAndSettle();
    // Only the name, age and city: no tier, flag, gender or status.
    expect(find.text('Anastasia Putri'), findsOneWidget);
    expect(find.text('23 tahun'), findsOneWidget);
    expect(find.text('Jakarta'), findsNWidgets(2));
    expect(find.text('Online'), findsOneWidget);

    await tester.tap(find.text('Lihat profil'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Anastasia Putri'), findsNothing);
  });
}
