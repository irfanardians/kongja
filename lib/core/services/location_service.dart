import 'package:flutter/foundation.dart';

import 'api_client.dart';

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

@immutable
class LocationCountry {
  const LocationCountry({
    required this.code,
    required this.name,
    this.nativeName,
    this.phoneCode,
    this.flag,
  });

  /// ISO 3166-1 alpha-2, e.g. "ID".
  final String code;
  final String name;
  final String? nativeName;

  /// "+62"
  final String? phoneCode;

  /// "🇮🇩"
  final String? flag;

  /// Whether a search typed by the user fits this country.
  bool matches(String query) {
    final needle = normalizeLocationText(query);
    if (needle.isEmpty) {
      return true;
    }
    if (RegExp(r'^\+?\d+$').hasMatch(needle)) {
      final digits = needle.replaceAll('+', '');
      return (phoneCode ?? '').replaceAll('+', '').startsWith(digits);
    }
    return normalizeLocationText(name).contains(needle) ||
        normalizeLocationText(nativeName ?? '').contains(needle) ||
        code.toLowerCase() == needle;
  }

  static LocationCountry? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final code = _text(json['code'])?.toUpperCase();
    final name = _text(json['name']);
    if (code == null || name == null) {
      return null;
    }
    return LocationCountry(
      code: code,
      name: name,
      nativeName: _text(json['native']),
      phoneCode: _text(json['phone_code']),
      flag: _text(json['flag']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LocationCountry && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

@immutable
class LocationCity {
  const LocationCity({required this.name, this.state});

  final String name;

  /// The province or state, e.g. "Jawa Barat".
  final String? state;

  static LocationCity? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final name = _text(json['name']);
    return name == null
        ? null
        : LocationCity(name: name, state: _text(json['state']));
  }
}

/// Lower case without accents, so "sao" finds "São Paulo".
String normalizeLocationText(String value) {
  const accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', //
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', //
    'ç': 'c', 'ñ': 'n', 'ý': 'y', 'ÿ': 'y',
  };
  final lower = value.trim().toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    out.write(accents[char] ?? char);
  }
  return out.toString();
}

/// Countries and cities for the register forms, from `/locations`.
class LocationService {
  LocationService._();

  static List<LocationCountry>? _countries;
  static final Map<String, List<LocationCity>> _cityCache = {};

  static Future<List<LocationCountry>> getCountries() async {
    final cached = _countries;
    if (cached != null) {
      return cached;
    }
    final decoded = await ApiClient.getJson(
      '/locations/countries',
      authorized: false,
      useCache: true,
      maxAge: const Duration(days: 7),
    );
    final rows = decoded is Map ? decoded['data'] : decoded;
    final countries = [
      if (rows is List)
        for (final row in rows) ?LocationCountry.fromJson(row),
    ];
    if (countries.isNotEmpty) {
      _countries = countries;
    }
    return countries;
  }

  /// Cities of [countryCode] matching [query]; the first ones when empty.
  static Future<List<LocationCity>> searchCities(
    String countryCode, {
    String query = '',
    int limit = 50,
  }) async {
    final key = '$countryCode|${normalizeLocationText(query)}|$limit';
    final cached = _cityCache[key];
    if (cached != null) {
      return cached;
    }
    final decoded = await ApiClient.getJson(
      '/locations/countries/${Uri.encodeComponent(countryCode)}/cities',
      queryParameters: {
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': '$limit',
      },
      authorized: false,
    );
    final rows = decoded is Map ? decoded['data'] : decoded;
    final cities = [
      if (rows is List)
        for (final row in rows) ?LocationCity.fromJson(row),
    ];
    _cityCache[key] = cities;
    return cities;
  }
}
