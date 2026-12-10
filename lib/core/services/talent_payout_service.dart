import 'dart:convert';

import 'api_client.dart';
import '../l10n/app_language.dart';

/// The talent's own coins, as the server counts them.
class TalentWalletSummary {
  const TalentWalletSummary({
    required this.available,
    required this.pendingWithdraw,
    required this.incoming,
  });

  /// Can be withdrawn now.
  final int available;

  /// Asked for, not paid yet.
  final int pendingWithdraw;

  /// Held for sessions still running; paid when they finish.
  final int incoming;

  factory TalentWalletSummary.fromJson(Map json) => TalentWalletSummary(
    available: _int(json['available_earning_coin_balance']),
    pendingWithdraw: _int(json['pending_withdraw_coin_balance']),
    incoming: _int(json['incoming_coin_balance']),
  );
}

/// A bank account or e-wallet the money is sent to. The number comes
/// masked ("•••• 7890"); only admins see it whole.
class PayoutAccount {
  const PayoutAccount({
    required this.id,
    required this.method,
    required this.providerName,
    required this.accountHolderName,
    required this.accountNumber,
    required this.isDefault,
  });

  final String id;

  /// `bank` or `ewallet`.
  final String method;
  final String providerName;
  final String accountHolderName;
  final String accountNumber;
  final bool isDefault;

  bool get isBank => method == 'bank';

  factory PayoutAccount.fromJson(Map json) => PayoutAccount(
    id: json['id']?.toString() ?? '',
    method: json['method']?.toString() ?? 'bank',
    providerName: json['provider_name']?.toString() ?? '',
    accountHolderName: json['account_holder_name']?.toString() ?? '',
    accountNumber: json['account_number']?.toString() ?? '',
    isDefault: json['is_default'] == true,
  );
}

/// One withdraw and where it is: waiting, paid, rejected or cancelled.
class WithdrawRequestItem {
  const WithdrawRequestItem({
    required this.id,
    required this.coinAmount,
    required this.status,
    required this.payoutAccount,
    this.decisionNote,
    this.payoutReference,
    this.createdAt,
    this.decidedAt,
  });

  final String id;
  final int coinAmount;

  /// pending, paid, rejected or cancelled.
  final String status;
  final PayoutAccount payoutAccount;
  final String? decisionNote;
  final String? payoutReference;
  final DateTime? createdAt;
  final DateTime? decidedAt;

  bool get isPending => status == 'pending';

  String get statusLabel => switch (status) {
    'pending' => tr('Processing', 'Diproses'),
    'paid' => tr('Paid', 'Dibayar'),
    'rejected' => tr('Rejected', 'Ditolak'),
    'cancelled' => tr('Cancelled', 'Dibatalkan'),
    _ => status,
  };

  factory WithdrawRequestItem.fromJson(Map json) => WithdrawRequestItem(
    id: json['id']?.toString() ?? '',
    coinAmount: _int(json['coin_amount']),
    status: json['status']?.toString() ?? 'pending',
    payoutAccount: PayoutAccount.fromJson(
      json['payout_account'] is Map ? json['payout_account'] as Map : const {},
    ),
    decisionNote: _text(json['decision_note']),
    payoutReference: _text(json['payout_reference']),
    createdAt: _date(json['created_at']),
    decidedAt: _date(json['decided_at']),
  );
}

/// The talent's wallet, payout accounts and withdraws.
class TalentPayoutService {
  const TalentPayoutService._();

  static Future<TalentWalletSummary> fetchWallet() async {
    final response = await ApiClient.get('/wallets/talent');
    final decoded = _decodeOrThrow(response.statusCode, response.body);
    return TalentWalletSummary.fromJson(_data(decoded) as Map? ?? const {});
  }

  static Future<List<PayoutAccount>> listAccounts() async {
    final response = await ApiClient.get('/wallets/payout-accounts');
    final decoded = _decodeOrThrow(response.statusCode, response.body);
    return _list(_data(decoded)).map(PayoutAccount.fromJson).toList();
  }

  static Future<PayoutAccount> addAccount({
    required String method,
    required String providerName,
    required String accountHolderName,
    required String accountNumber,
    bool isDefault = false,
  }) async {
    final response = await ApiClient.postJson(
      '/wallets/payout-accounts',
      authorized: true,
      body: {
        'method': method,
        'provider_name': providerName.trim(),
        'account_holder_name': accountHolderName.trim(),
        'account_number': accountNumber.replaceAll(RegExp(r'[\s-]'), ''),
        'is_default': isDefault,
      },
    );
    final decoded = _decodeOrThrow(response.statusCode, response.body);
    return PayoutAccount.fromJson(_data(decoded) as Map? ?? const {});
  }

  static Future<void> removeAccount(String id) async {
    final response = await ApiClient.delete('/wallets/payout-accounts/$id');
    _decodeOrThrow(response.statusCode, response.body);
  }

  static Future<List<WithdrawRequestItem>> listWithdraws() async {
    final response = await ApiClient.get('/wallets/withdraw-requests');
    final decoded = _decodeOrThrow(response.statusCode, response.body);
    return _list(_data(decoded)).map(WithdrawRequestItem.fromJson).toList();
  }

  static Future<WithdrawRequestItem> withdraw({
    required int coinAmount,
    required String payoutAccountId,
  }) async {
    final response = await ApiClient.postJson(
      '/wallets/talent/withdraw',
      authorized: true,
      body: {'coin_amount': coinAmount, 'payout_account_id': payoutAccountId},
    );
    final decoded = _decodeOrThrow(response.statusCode, response.body);
    final data = _data(decoded);
    final request = data is Map ? data['withdraw_request'] : null;
    return WithdrawRequestItem.fromJson(request is Map ? request : const {});
  }

  static Future<void> cancelWithdraw(String id) async {
    final response = await ApiClient.postJson(
      '/wallets/withdraw-requests/$id/cancel',
      authorized: true,
    );
    _decodeOrThrow(response.statusCode, response.body);
  }

  static Object? _decodeOrThrow(int status, String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      decoded = null;
    }
    if (status >= 200 && status < 300) {
      return decoded;
    }
    final raw = decoded is Map ? decoded['message'] : null;
    final message = raw is List ? raw.join(' ') : raw?.toString();
    throw ApiClientException(errorMessage(status, message));
  }

  /// The server already writes most of these in Indonesian.
  static String errorMessage(int status, String? serverMessage) {
    final text = serverMessage?.trim() ?? '';
    if (text.toLowerCase().contains('not sufficient')) {
      return tr('Not enough coins.', 'Saldo koin tidak cukup.');
    }
    if ((status == 400 || status == 404 || status == 409) &&
        text.isNotEmpty &&
        !RegExp(r'^[A-Za-z_ ]+ (must|should) ').hasMatch(text)) {
      return text;
    }
    if (status == 400) {
      return tr(
        'The data is incomplete or invalid.',
        'Data belum lengkap atau tidak valid.',
      );
    }
    if (status == 401) {
      return tr(
        'Your session has ended. Please sign in again.',
        'Sesi kamu berakhir. Silakan masuk lagi.',
      );
    }
    if (status == 403) {
      return tr(
        'This account cannot withdraw coins.',
        'Akun ini tidak bisa mencairkan koin.',
      );
    }
    return tr(
      'Something went wrong. Please try again shortly.',
      'Terjadi kesalahan. Coba lagi sebentar lagi.',
    );
  }
}

Object? _data(Object? decoded) => decoded is Map ? decoded['data'] : null;

Iterable<Map> _list(Object? value) =>
    value is List ? value.whereType<Map>() : const <Map>[];

int _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? 0,
  _ => 0,
};

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();
