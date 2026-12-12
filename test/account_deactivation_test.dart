import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/auth_service.dart';

void main() {
  test('a temporary deactivation shows the reason and the end', () {
    final until = DateTime(2030, 1, 17, 9, 5);
    final message = AuthService.deactivationMessage({
      'code': 'account_deactivated',
      'reason': 'Talent tidak datang: 2x tidak hadir',
      'until': until.toUtc().toIso8601String(),
    });
    expect(message, contains('Talent tidak datang: 2x tidak hadir'));
    expect(message, contains('17/01/2030 09:05'));
  });

  test('a permanent deactivation says so', () {
    final message = AuthService.deactivationMessage({
      'code': 'account_deactivated',
      'reason': 'Pelecehan seksual',
      'until': null,
    });
    expect(message, contains('Pelecehan seksual'));
    expect(message, anyOf(contains('permanen'), contains('permanently')));
  });
}
