import 'dart:async';

import 'package:kongja/core/l10n/app_language.dart';

/// Tests check the Indonesian text, whatever the machine's language is.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  appLanguage.value = AppLanguage.indonesian;
  await testMain();
}
