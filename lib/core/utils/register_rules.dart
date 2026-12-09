/// Same rules as `registration-validators.util.ts` in the backend.
const int minimumRegisterAge = 18;

const String passwordRuleMessage =
    'Password minimal 8 karakter dan harus berisi huruf besar, huruf kecil, angka, dan simbol.';

const String minimumAgeMessage =
    'Usia minimal $minimumRegisterAge tahun untuk mendaftar.';

bool isStrongPassword(String value) => RegExp(
  r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^A-Za-z0-9\s]).{8,}$',
).hasMatch(value);

/// The last birth date that is old enough today. The server counts in WIB.
DateTime latestAllowedBirthDate([DateTime? now]) {
  final today = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  final latest = DateTime(
    today.year - minimumRegisterAge,
    today.month,
    today.day,
  );
  // On February 29 that day may not exist, and Dart moves it to March 1.
  return latest.month == today.month
      ? latest
      : DateTime(today.year - minimumRegisterAge, today.month + 1, 0);
}

bool isOldEnough(DateTime birthDate) =>
    !birthDate.isAfter(latestAllowedBirthDate());
