import 'dart:convert';

import 'api_client.dart';
import '../l10n/app_language.dart';

/// What a redeemed voucher gave the user.
class VoucherClaimResult {
  const VoucherClaimResult({
    required this.coinsAdded,
    required this.newBalance,
  });

  final int coinsAdded;
  final int newBalance;
}

class UserWalletService {
  UserWalletService._();

  static const Duration _cacheMaxAge = Duration(minutes: 2);

  static Future<int> getAvailableCoinBalance({
    bool forceRefresh = false,
  }) async {
    final decoded = await ApiClient.getJson(
      '/wallets/user',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: _cacheMaxAge,
    );

    return _extractAvailableCoinBalance(decoded);
  }

  /// True when the server runs in free coin mode (every service costs 0), as
  /// of the last wallet read. Then the app must not refuse on balance.
  static bool get isFreeCoinMode {
    final decoded = ApiClient.peekCachedJson('/wallets/user');
    if (decoded is Map<String, dynamic>) {
      final data = decoded['data'];
      if (data is Map<String, dynamic>) {
        return data['free_coin_mode'] == true;
      }
    }
    return false;
  }

  static int? peekCachedAvailableCoinBalance() {
    final decoded = ApiClient.peekCachedJson(
      '/wallets/user',
      maxAge: _cacheMaxAge,
    );

    if (decoded == null) {
      return null;
    }

    return _extractAvailableCoinBalance(decoded);
  }

  /// Coins on hold for bookings and call sessions. They are still the user's,
  /// but cannot be spent until they are paid out or refunded.
  static Future<int> getHeldCoinBalance({bool forceRefresh = false}) async {
    final decoded = await ApiClient.getJson(
      '/wallets/user',
      useCache: true,
      forceRefresh: forceRefresh,
      maxAge: _cacheMaxAge,
    );

    return _extractField(decoded, 'pending_coin_balance');
  }

  static int? peekCachedHeldCoinBalance() {
    final decoded = ApiClient.peekCachedJson(
      '/wallets/user',
      maxAge: _cacheMaxAge,
    );

    return decoded == null
        ? null
        : _extractField(decoded, 'pending_coin_balance');
  }

  /// Redeems a 16 digit agency voucher code into the user's wallet.
  /// Throws [ApiClientException] with a message ready to show the user.
  static Future<VoucherClaimResult> claimVoucher(String code) async {
    final digits = voucherDigits(code);
    final response = await ApiClient.postJson(
      '/wallets/user/claim-voucher',
      body: {'voucher_code': digits},
      authorized: true,
    );

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final serverMessage = decoded is Map ? decoded['message'] : null;
      throw ApiClientException(
        voucherErrorMessage(
          response.statusCode,
          serverMessage is List
              ? serverMessage.join(' ')
              : serverMessage?.toString(),
        ),
      );
    }

    // The balance changed: next reads must ask the server again.
    ApiClient.invalidateCache('/wallets/user');

    final data = decoded is Map ? decoded['data'] : null;
    final wallet = data is Map ? data['wallet'] : null;
    final voucher = data is Map ? data['voucher'] : null;
    final transaction = data is Map ? data['transaction'] : null;
    return VoucherClaimResult(
      coinsAdded: _intValue(
        (voucher is Map ? voucher['coin_amount'] : null) ??
            (transaction is Map ? transaction['coin_amount'] : null),
      ),
      newBalance: _intValue(
        wallet is Map ? wallet['available_coin_balance'] : null,
      ),
    );
  }

  /// Only the digits of what the user typed or pasted.
  static String voucherDigits(String input) =>
      input.replaceAll(RegExp(r'\D'), '');

  /// The message to show when a voucher cannot be redeemed.
  static String voucherErrorMessage(int status, String? serverMessage) {
    switch (status) {
      case 404:
        return tr(
          'Voucher code not found. Please check the 16 digits.',
          'Kode voucher tidak ditemukan. Periksa lagi 16 angkanya.',
        );
      case 400:
        if ((serverMessage ?? '').contains('no longer active')) {
          return tr(
            'This voucher code has already been used or is no longer valid.',
            'Kode voucher ini sudah dipakai atau tidak berlaku lagi.',
          );
        }
        return tr(
          'The voucher code must be 16 digits.',
          'Kode voucher harus 16 angka.',
        );
      case 429:
        // The server already explains how long to wait, in Indonesian.
        return serverMessage ??
            tr(
              'Too many wrong codes. Please try again later.',
              'Terlalu banyak kode yang salah. Coba lagi nanti.',
            );
      case 401:
        return tr(
          'Your session has ended. Please sign in again.',
          'Sesi masuk berakhir. Silakan masuk lagi.',
        );
      case 403:
        return tr(
          'Only user accounts can redeem vouchers.',
          'Hanya akun pengguna yang bisa menukar voucher.',
        );
      default:
        return tr(
          'Failed to redeem the voucher. Please try again shortly.',
          'Gagal menukar voucher. Coba lagi sebentar lagi.',
        );
    }
  }

  static int _extractField(dynamic decoded, String key) {
    if (decoded is Map<String, dynamic>) {
      final nestedData = decoded['data'];
      if (nestedData is Map<String, dynamic> && nestedData.containsKey(key)) {
        return _intValue(nestedData[key]);
      }
      return _intValue(decoded[key]);
    }
    return 0;
  }

  static int _extractAvailableCoinBalance(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      final nestedData = decoded['data'];
      if (nestedData is Map<String, dynamic>) {
        final nestedBalance = _intValue(nestedData['available_coin_balance']);
        if (nestedBalance >= 0) {
          return nestedBalance;
        }
      }

      final rootBalance = _intValue(decoded['available_coin_balance']);
      if (rootBalance >= 0) {
        return rootBalance;
      }
    }

    return 0;
  }

  static int _intValue(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }
}
