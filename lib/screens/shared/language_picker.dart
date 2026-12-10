import 'package:flutter/material.dart';

import '../../core/l10n/app_language.dart';

/// Name of the chosen language, for a menu subtitle.
String languageLabel(BuildContext context) => switch (appLanguage.value) {
  AppLanguage.system => tr(
    'Same as phone (${appIsIndonesian ? 'Indonesian' : 'English'})',
    'Ikuti bahasa HP (${appIsIndonesian ? 'Indonesia' : 'Inggris'})',
  ),
  AppLanguage.indonesian => 'Bahasa Indonesia',
  AppLanguage.english => 'English',
};

/// Lets the person pick the app language, or follow the phone's.
Future<void> showLanguagePicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => const _LanguageSheet(),
  );
}

class _LanguageSheet extends StatelessWidget {
  const _LanguageSheet();

  @override
  Widget build(BuildContext context) {
    final options = [
      (
        AppLanguage.system,
        tr('Same as phone', 'Ikuti bahasa HP'),
        tr(
          'Indonesian if the phone uses Indonesian, otherwise English',
          'Indonesia jika HP berbahasa Indonesia, selain itu bahasa Inggris',
        ),
      ),
      (AppLanguage.indonesian, 'Bahasa Indonesia', null),
      (AppLanguage.english, 'English', null),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE0D8CF),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Language', 'Bahasa'),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1F1A17),
              ),
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<AppLanguage>(
              valueListenable: appLanguage,
              builder: (context, current, _) => RadioGroup<AppLanguage>(
                groupValue: current,
                onChanged: (language) {
                  if (language != null) {
                    appLanguage.choose(language);
                    Navigator.of(context).pop();
                  }
                },
                child: Column(
                  children: [
                    for (final (language, title, subtitle) in options)
                      RadioListTile<AppLanguage>(
                        value: language,
                        contentPadding: EdgeInsets.zero,
                        activeColor: const Color(0xFF8B5A3C),
                        title: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: subtitle == null ? null : Text(subtitle),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
