import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/l10n/app_language.dart';
import 'package:kongja/screens/shared/language_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => appLanguage.value = AppLanguage.indonesian);

  test('the phone language picks Indonesian or English', () {
    expect(resolveAppLocale(const [Locale('id', 'ID')]), const Locale('id'));
    // Android's old code for Indonesian.
    expect(resolveAppLocale(const [Locale('in')]), const Locale('id'));
    expect(resolveAppLocale(const [Locale('en', 'US')]), const Locale('en'));
    // Any other language falls back to English.
    expect(resolveAppLocale(const [Locale('ja')]), const Locale('en'));
    expect(
      resolveAppLocale(const [Locale('ja'), Locale('id')]),
      const Locale('id'),
    );
  });

  testWidgets('choosing a language switches the text and is remembered', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                Text(tr('Settings', 'Pengaturan')),
                TextButton(
                  onPressed: () => showLanguagePicker(context),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Pengaturan'), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('settings.app_language'), 'english');
  });
}
