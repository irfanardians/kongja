import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/utils/country_code.dart';

void main() {
  test('reads the flag code from the code, the name, then the phone code', () {
    expect(countryCodeFor(code: 'ph'), 'PH');
    expect(countryCodeFor(country: 'Indonesia'), 'ID');
    expect(countryCodeFor(country: ' Filipina '), 'PH');
    expect(countryCodeFor(country: 'Malaysia'), 'MY'); // not "MA" (Morocco)
    expect(countryCodeFor(country: 'Korea Selatan'), 'KR');
    expect(countryCodeFor(country: 'Wakanda', phoneCode: '+62'), 'ID');
    expect(countryCodeFor(code: '+63'), 'PH');
    // The country name wins over the phone number's country.
    expect(countryCodeFor(country: 'Japan', phoneCode: '+62'), 'JP');
  });

  test('unknown stays empty instead of guessing a flag', () {
    expect(countryCodeFor(), '');
    expect(countryCodeFor(country: 'Wakanda'), '');
  });
}
