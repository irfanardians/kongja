import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/location_service.dart';
import '../../core/l10n/app_language.dart';
import 'skeleton.dart';

const _ink = Color(0xFF1F2937);
const _soft = Color(0xFF6B7280);
const _accent = Color(0xFF8B5A3C);

/// Ties the country, phone code and city fields of a register form together:
/// picking a country fills its phone code and clears a city of another
/// country; the city list only has cities of the chosen country.
class RegisterLocationController extends ChangeNotifier {
  RegisterLocationController({
    required this.country,
    required this.phoneCode,
    required this.city,
  });

  final TextEditingController country;
  final TextEditingController phoneCode;
  final TextEditingController city;

  LocationCountry? _selectedCountry;
  LocationCountry? get selectedCountry => _selectedCountry;

  void selectCountry(LocationCountry picked) {
    final changed = _selectedCountry?.code != picked.code;
    _selectedCountry = picked;
    country.text = picked.name;
    final code = picked.phoneCode;
    if (code != null) {
      phoneCode.text = code;
    }
    if (changed) {
      city.clear();
    }
    notifyListeners();
  }

  void selectCity(String name) {
    city.text = name;
    notifyListeners();
  }

  Future<void> pickCountry(BuildContext context) async {
    final picked = await showCountryPicker(
      context,
      selectedCode: _selectedCountry?.code,
    );
    if (picked != null) {
      selectCountry(picked);
    }
  }

  Future<void> pickCity(BuildContext context) async {
    final selected = _selectedCountry;
    if (selected == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr('Choose a country first', 'Pilih negara terlebih dahulu'),
          ),
        ),
      );
      return;
    }
    final picked = await showCityPicker(context, country: selected);
    if (picked != null) {
      selectCity(picked);
    }
  }
}

Widget _handle() => Center(
  child: Container(
    width: 40,
    height: 4,
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: const Color(0xFFE0D8CF),
      borderRadius: BorderRadius.circular(2),
    ),
  ),
);

InputDecoration _searchDecoration(String hint) => InputDecoration(
  hintText: hint,
  prefixIcon: const Icon(Icons.search_rounded),
  filled: true,
  fillColor: const Color(0xFFF5F3F0),
  contentPadding: const EdgeInsets.symmetric(vertical: 12),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide.none,
  ),
);

Future<T?> _sheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: child,
      ),
    ),
  );
}

/// A searchable list of all countries with flag and phone code.
Future<LocationCountry?> showCountryPicker(
  BuildContext context, {
  String? selectedCode,
}) => _sheet(context, _CountryPicker(selectedCode: selectedCode));

/// A searchable list of the cities of [country]. Returns the city name; a
/// name typed by hand when the city is not listed.
Future<String?> showCityPicker(
  BuildContext context, {
  required LocationCountry country,
}) => _sheet(context, _CityPicker(country: country));

class _CountryPicker extends StatefulWidget {
  const _CountryPicker({this.selectedCode});

  final String? selectedCode;

  @override
  State<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends State<_CountryPicker> {
  List<LocationCountry>? _countries;
  String _query = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final countries = await LocationService.getCountries();
      if (mounted) {
        setState(() {
          _countries = countries;
          _failed = countries.isEmpty;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final countries = _countries;
    final visible = countries == null
        ? const <LocationCountry>[]
        : countries.where((country) => country.matches(_query)).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          _handle(),
          Text(
            tr('Choose a country', 'Pilih negara'),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            autofocus: false,
            decoration: _searchDecoration(
              tr(
                'Search a country or code, e.g. +62',
                'Cari negara atau kode, mis. +62',
              ),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _failed
                ? _Retry(
                    message: tr(
                      'The country list could not be loaded.',
                      'Daftar negara belum bisa dimuat.',
                    ),
                    onRetry: _load,
                  )
                : countries == null
                ? const SkeletonList(avatar: false, rows: 10)
                : visible.isEmpty
                ? Center(
                    child: Text(
                      tr('Country not found', 'Negara tidak ditemukan'),
                      style: TextStyle(color: _soft),
                    ),
                  )
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final country = visible[index];
                      final selected = country.code == widget.selectedCode;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: Text(
                          country.flag ?? '🏳️',
                          style: const TextStyle(fontSize: 26),
                        ),
                        title: Text(
                          country.name,
                          style: TextStyle(
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        subtitle:
                            country.nativeName != null &&
                                country.nativeName != country.name
                            ? Text(
                                country.nativeName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (country.phoneCode != null)
                              Text(
                                country.phoneCode!,
                                style: const TextStyle(color: _soft),
                              ),
                            if (selected) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.check_circle_rounded,
                                color: _accent,
                              ),
                            ],
                          ],
                        ),
                        onTap: () => Navigator.of(context).pop(country),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _CityPicker extends StatefulWidget {
  const _CityPicker({required this.country});

  final LocationCountry country;

  @override
  State<_CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<_CityPicker> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  List<LocationCity>? _cities;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _load(value));
    setState(() {});
  }

  Future<void> _load(String query) async {
    final request = ++_request;
    setState(() => _failed = false);
    try {
      final cities = await LocationService.searchCities(
        widget.country.code,
        query: query,
      );
      if (mounted && request == _request) {
        setState(() => _cities = cities);
      }
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _cities = const [];
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = _cities;
    final typed = _search.text.trim();
    final exact = cities?.any(
      (city) =>
          normalizeLocationText(city.name) == normalizeLocationText(typed),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          _handle(),
          Text(
            tr(
              'Choose a city · ${widget.country.flag ?? ''} ${widget.country.name}',
              'Pilih kota · ${widget.country.flag ?? ''} ${widget.country.name}',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            decoration: _searchDecoration(
              tr('Search a city or province', 'Cari kota atau provinsi'),
            ),
            onChanged: _onChanged,
          ),
          const SizedBox(height: 8),
          if (typed.isNotEmpty && exact != true)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.edit_location_alt_outlined),
              title: Text(tr('Use "$typed"', 'Pakai "$typed"')),
              subtitle: Text(
                tr(
                  'My city is not on the list',
                  'Kota saya tidak ada di daftar',
                ),
              ),
              onTap: () => Navigator.of(context).pop(typed),
            ),
          Expanded(
            child: cities == null
                ? const SkeletonList(avatar: false, rows: 10)
                : cities.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _failed
                            ? tr(
                                'The city list could not be loaded. Type your city in the search box, then choose "Use".',
                                'Daftar kota belum bisa dimuat. Ketik nama '
                                    'kotamu di kolom pencarian lalu pilih '
                                    '"Pakai".',
                              )
                            : typed.isEmpty
                            ? tr(
                                'There is no city list for this country yet. Type your city in the search box.',
                                'Belum ada daftar kota untuk negara ini. Ketik '
                                    'nama kotamu di kolom pencarian.',
                              )
                            : tr('City not found.', 'Kota tidak ditemukan.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _soft, height: 1.4),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: cities.length,
                    itemBuilder: (context, index) {
                      final city = cities[index];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: const Icon(
                          Icons.location_city_rounded,
                          color: _soft,
                        ),
                        title: Text(city.name),
                        subtitle: city.state == null ? null : Text(city.state!),
                        onTap: () => Navigator.of(context).pop(city.name),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: const TextStyle(color: _soft)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onRetry,
            child: Text(tr('Try again', 'Coba lagi')),
          ),
        ],
      ),
    );
  }
}
