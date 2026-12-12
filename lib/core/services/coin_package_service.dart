import 'dart:convert';

import 'api_client.dart';

/// How a package is discounted: a percent shows "OFF x%", an amount only
/// strikes the old price through.
enum CoinDiscountType { none, percent, amount }

/// A coin package the admin put on sale, e.g. 1000 coins for Rp100.000.
class CoinPackageData {
  const CoinPackageData({
    required this.id,
    required this.coins,
    required this.currency,
    required this.price,
    required this.finalPrice,
    this.discountType = CoinDiscountType.none,
    this.discountPercent = 0,
    this.label = '',
  });

  final String id;
  final int coins;

  /// ISO code, e.g. IDR.
  final String currency;

  /// Before the discount.
  final num price;

  /// What the user pays.
  final num finalPrice;
  final CoinDiscountType discountType;
  final int discountPercent;

  /// A short badge set by the admin, e.g. "Terlaris"; empty: none.
  final String label;

  bool get hasDiscount =>
      discountType != CoinDiscountType.none && finalPrice < price;

  static CoinPackageData? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final coins = json['coin_amount'];
    final price = num.tryParse('${json['price']}');
    final finalPrice = num.tryParse('${json['final_price']}') ?? price;
    if (coins is! num || coins <= 0 || price == null || finalPrice == null) {
      return null;
    }
    final type = switch (json['discount_type']) {
      'percent' => CoinDiscountType.percent,
      'amount' => CoinDiscountType.amount,
      _ => CoinDiscountType.none,
    };
    final percent = json['discount_percent'];
    return CoinPackageData(
      id: json['id']?.toString() ?? '',
      coins: coins.toInt(),
      currency: (json['currency']?.toString() ?? 'IDR').toUpperCase(),
      price: price,
      finalPrice: finalPrice,
      discountType: type,
      discountPercent: percent is num ? percent.toInt() : 0,
      label: json['label']?.toString().trim() ?? '',
    );
  }
}

/// Currencies paid in whole units only (same list as the server).
const _wholeUnitCurrencies = {'IDR', 'JPY', 'KRW', 'VND'};

/// "Rp100.000" for IDR; other currencies as "USD 4.99".
String formatMoney(num value, String currency) {
  final whole = _wholeUnitCurrencies.contains(currency);
  final fixed = value.abs().toStringAsFixed(whole ? 0 : 2);
  final parts = fixed.split('.');
  final grouped = _group(parts.first, whole ? '.' : ',');
  final amount = parts.length > 1 ? '$grouped.${parts[1]}' : grouped;
  final sign = value < 0 ? '-' : '';
  return currency == 'IDR' ? '${sign}Rp$amount' : '$sign$currency $amount';
}

/// 1000 -> "1.000".
String groupDigits(int value) =>
    (value < 0 ? '-' : '') + _group('${value.abs()}', '.');

String _group(String digits, String separator) {
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      out.write(separator);
    }
    out.write(digits[i]);
  }
  return '$out';
}

class CoinPackageService {
  CoinPackageService._();

  /// Packages are sold per country; only Indonesia for now.
  static const country = 'ID';

  /// The packages on sale, fewest coins first. Throws when the server
  /// cannot be reached, so the screen can offer to try again.
  static Future<List<CoinPackageData>> fetch() async {
    final response = await ApiClient.get(
      '/coin-packages',
      queryParameters: {'country': country},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('coin packages: ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) {
      return const [];
    }
    return data
        .map(CoinPackageData.fromJson)
        .whereType<CoinPackageData>()
        .toList();
  }
}
