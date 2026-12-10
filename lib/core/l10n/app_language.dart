import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's language: the phone's, or one the person picked.
enum AppLanguage { system, indonesian, english }

/// Languages the app is written in. Any other phone language gets English.
const List<Locale> appSupportedLocales = [Locale('id'), Locale('en')];

/// Picks the app language for the phone's languages, in the phone's order.
Locale resolveAppLocale(List<Locale>? phoneLocales) {
  for (final locale in phoneLocales ?? const <Locale>[]) {
    // "in" is Android's old code for Indonesian.
    if (locale.languageCode == 'id' || locale.languageCode == 'in') {
      return const Locale('id');
    }
    if (locale.languageCode == 'en') {
      return const Locale('en');
    }
  }
  return const Locale('en');
}

/// Holds the chosen language and remembers it on the phone.
class AppLanguageController extends ValueNotifier<AppLanguage> {
  AppLanguageController() : super(AppLanguage.system);

  static const String _key = 'settings.app_language';

  bool _watchingPhone = false;

  Future<void> load() async {
    if (!_watchingPhone) {
      _watchingPhone = true;
      WidgetsBinding.instance.addObserver(_PhoneLanguageObserver(this));
    }
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_key);
    value = AppLanguage.values.firstWhere(
      (language) => language.name == saved,
      orElse: () => AppLanguage.system,
    );
  }

  Future<void> choose(AppLanguage language) async {
    value = language;
    refreshAppText();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, language.name);
  }

  /// Null follows the phone.
  Locale? get locale => switch (value) {
    AppLanguage.system => null,
    AppLanguage.indonesian => const Locale('id'),
    AppLanguage.english => const Locale('en'),
  };
}

/// Rebuilds every screen, so text already on screen switches language too.
void refreshAppText() {
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => WidgetsBinding.instance.reassembleApplication(),
  );
  WidgetsBinding.instance.scheduleFrame();
}

/// The phone's language changed while the app follows it.
class _PhoneLanguageObserver with WidgetsBindingObserver {
  _PhoneLanguageObserver(this.controller);

  final AppLanguageController controller;

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (controller.value == AppLanguage.system) {
      refreshAppText();
    }
  }
}

final AppLanguageController appLanguage = AppLanguageController();

/// Whether the app shows Indonesian now: the chosen language, or the phone's.
bool get appIsIndonesian =>
    (appLanguage.locale ??
            resolveAppLocale(PlatformDispatcher.instance.locales))
        .languageCode ==
    'id';

/// The text in the app's current language.
String tr(String english, String indonesian) =>
    appIsIndonesian ? indonesian : english;

/// "January".."December" in the app's language.
List<String> get monthNamesFull => appIsIndonesian
    ? const [
        'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', //
        'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
      ]
    : const [
        'January', 'February', 'March', 'April', 'May', 'June', //
        'July', 'August', 'September', 'October', 'November', 'December',
      ];

/// "Jan".."Dec" in the app's language.
List<String> get monthNamesShort => appIsIndonesian
    ? const [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', //
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
      ]
    : const [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];

/// Short weekday names, Monday first (DateTime.weekday - 1).
List<String> get weekdayNamesShort => appIsIndonesian
    ? const ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min']
    : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Short weekday names, Sunday first, for calendar headers.
List<String> get weekdayNamesShortSundayFirst => [
  weekdayNamesShort.last,
  ...weekdayNamesShort.take(6),
];
