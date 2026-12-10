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

    expect(find.text('Sari, 24'), findsOneWidget);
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
}
