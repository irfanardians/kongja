import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/location_service.dart';

void main() {
  const indonesia = LocationCountry(
    code: 'ID',
    name: 'Indonesia',
    phoneCode: '+62',
  );
  const brazil = LocationCountry(
    code: 'BR',
    name: 'Brazil',
    nativeName: 'Brasil',
    phoneCode: '+55',
  );

  test('a country is found by name, native name, code or phone code', () {
    expect(indonesia.matches('indo'), isTrue);
    expect(indonesia.matches('id'), isTrue);
    expect(indonesia.matches('+62'), isTrue);
    expect(indonesia.matches('62'), isTrue);
    expect(indonesia.matches('+65'), isFalse);
    expect(brazil.matches('brasil'), isTrue);
    expect(brazil.matches('indo'), isFalse);
  });

  test('search ignores accents and case', () {
    expect(normalizeLocationText(' São Paulo '), 'sao paulo');
    expect(normalizeLocationText('Zürich'), 'zurich');
  });

  test('reads countries and cities from the server', () {
    expect(
      LocationCountry.fromJson({
        'code': 'id',
        'name': 'Indonesia',
        'phone_code': '+62',
        'flag': '🇮🇩',
      }),
      indonesia,
    );
    expect(LocationCountry.fromJson({'name': 'No code'}), isNull);
    final city = LocationCity.fromJson({
      'name': 'Bandung',
      'state': 'Jawa Barat',
    })!;
    expect(city.name, 'Bandung');
    expect(city.state, 'Jawa Barat');
  });
}
