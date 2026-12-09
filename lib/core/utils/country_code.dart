/// Works out the two-letter ISO country code used for flags.
///
/// Profiles store the country as free text ("Indonesia", "Filipina"), so the
/// code is taken from, in order: a code the server already sent, the country
/// name, then the phone country code. Returns '' when none of them is known,
/// so the caller shows a neutral badge instead of a wrong flag.
String countryCodeFor({Object? code, Object? country, Object? phoneCode}) {
  final rawCode = _text(code);
  if (RegExp(r'^[A-Za-z]{2}$').hasMatch(rawCode)) {
    return rawCode.toUpperCase();
  }

  final name = _text(country).toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(r'^[a-z]{2}$').hasMatch(name)) {
    return name.toUpperCase();
  }
  final byName = _countryNames[name];
  if (byName != null) {
    return byName;
  }

  // A phone code may also arrive in the code field, e.g. "+62".
  for (final value in [phoneCode, code]) {
    final digits = _text(value).replaceAll(RegExp(r'\D'), '');
    final byPhone = _phoneCodes[digits];
    if (byPhone != null) {
      return byPhone;
    }
  }

  return '';
}

String _text(Object? value) => value == null ? '' : value.toString().trim();

/// English and Indonesian names, lower case.
const Map<String, String> _countryNames = {
  'indonesia': 'ID',
  'philippines': 'PH',
  'filipina': 'PH',
  'thailand': 'TH',
  'vietnam': 'VN',
  'viet nam': 'VN',
  'malaysia': 'MY',
  'singapore': 'SG',
  'singapura': 'SG',
  'brunei': 'BN',
  'brunei darussalam': 'BN',
  'cambodia': 'KH',
  'kamboja': 'KH',
  'laos': 'LA',
  'myanmar': 'MM',
  'timor leste': 'TL',
  'timor-leste': 'TL',
  'japan': 'JP',
  'jepang': 'JP',
  'south korea': 'KR',
  'korea selatan': 'KR',
  'korea': 'KR',
  'china': 'CN',
  'tiongkok': 'CN',
  'cina': 'CN',
  'taiwan': 'TW',
  'hong kong': 'HK',
  'india': 'IN',
  'australia': 'AU',
  'new zealand': 'NZ',
  'selandia baru': 'NZ',
  'united states': 'US',
  'united states of america': 'US',
  'usa': 'US',
  'amerika serikat': 'US',
  'amerika': 'US',
  'canada': 'CA',
  'kanada': 'CA',
  'united kingdom': 'GB',
  'great britain': 'GB',
  'uk': 'GB',
  'inggris': 'GB',
  'netherlands': 'NL',
  'belanda': 'NL',
  'germany': 'DE',
  'jerman': 'DE',
  'france': 'FR',
  'prancis': 'FR',
  'perancis': 'FR',
  'russia': 'RU',
  'rusia': 'RU',
  'brazil': 'BR',
  'brasil': 'BR',
  'saudi arabia': 'SA',
  'arab saudi': 'SA',
  'united arab emirates': 'AE',
  'uni emirat arab': 'AE',
};

const Map<String, String> _phoneCodes = {
  '62': 'ID',
  '63': 'PH',
  '66': 'TH',
  '84': 'VN',
  '60': 'MY',
  '65': 'SG',
  '673': 'BN',
  '855': 'KH',
  '856': 'LA',
  '95': 'MM',
  '670': 'TL',
  '81': 'JP',
  '82': 'KR',
  '86': 'CN',
  '886': 'TW',
  '852': 'HK',
  '91': 'IN',
  '61': 'AU',
  '64': 'NZ',
  '1': 'US',
  '44': 'GB',
  '31': 'NL',
  '49': 'DE',
  '33': 'FR',
  '7': 'RU',
  '55': 'BR',
  '966': 'SA',
  '971': 'AE',
};
