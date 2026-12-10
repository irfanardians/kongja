import '../config/api_config.dart';
import 'api_client.dart';
import '../l10n/app_language.dart';

int _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? num.tryParse(v)?.toInt() ?? 0,
  _ => 0,
};

double? _double(Object? value) => switch (value) {
  final num v => v.toDouble(),
  final String v => double.tryParse(v),
  _ => null,
};

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toLocal();

Map<String, dynamic>? _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

/// The talent on the other side of a transaction.
class WalletCounterparty {
  const WalletCounterparty({
    required this.accountId,
    required this.displayName,
    this.avatarUrl,
    this.countryCode,
  });

  final String accountId;
  final String displayName;
  final String? avatarUrl;
  final String? countryCode;

  static WalletCounterparty? fromJson(Object? json) {
    final map = _map(json);
    if (map == null) {
      return null;
    }
    return WalletCounterparty(
      accountId: _text(map['account_id']) ?? '',
      displayName: _text(map['display_name']) ?? 'Talent',
      avatarUrl: switch (_text(map['avatar_url'])) {
        final String url => ApiConfig.resolveExternalUrl(url),
        null => null,
      },
      countryCode: _text(map['country_code']),
    );
  }
}

/// The purchase receipt of a top up.
class WalletInvoice {
  const WalletInvoice({
    required this.invoiceNumber,
    required this.coinAmount,
    this.exchangeRate,
    this.priceAmount,
    this.currency,
    this.paymentMethod,
    this.paidAt,
    this.notes,
  });

  final String invoiceNumber;
  final int coinAmount;
  final double? exchangeRate;
  final double? priceAmount;
  final String? currency;
  final String? paymentMethod;
  final DateTime? paidAt;
  final String? notes;

  static WalletInvoice? fromJson(Object? json) {
    final map = _map(json);
    if (map == null) {
      return null;
    }
    return WalletInvoice(
      invoiceNumber: _text(map['invoice_number']) ?? '-',
      coinAmount: _int(map['coin_amount']),
      exchangeRate: _double(map['exchange_rate']),
      priceAmount: _double(map['price_amount']),
      currency: _text(map['currency']),
      paymentMethod: _text(map['payment_method']),
      paidAt: _date(map['paid_at']),
      notes: _text(map['notes']),
    );
  }
}

/// The chat, call or meet a transaction paid for.
class WalletService {
  const WalletService({
    required this.type,
    this.referenceId,
    this.roomStatus,
    this.startedAt,
    this.endedAt,
    this.bookingStatus,
    this.date,
    this.startHour,
    this.durationHours,
    this.eventType,
  });

  final String type;
  final String? referenceId;
  final String? roomStatus;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String? bookingStatus;
  final String? date;
  final int? startHour;
  final int? durationHours;
  final String? eventType;

  Duration? get duration {
    final start = startedAt;
    final end = endedAt;
    if (start == null || end == null || end.isBefore(start)) {
      return null;
    }
    return end.difference(start);
  }

  static WalletService? fromJson(Object? json) {
    final map = _map(json);
    if (map == null) {
      return null;
    }
    return WalletService(
      type: _text(map['type']) ?? '',
      referenceId: _text(map['reference_id']),
      roomStatus: _text(map['room_status']),
      startedAt: _date(map['started_at']),
      endedAt: _date(map['ended_at']),
      bookingStatus: _text(map['booking_status']),
      date: _text(map['date']),
      startHour: map['start_hour'] == null ? null : _int(map['start_hour']),
      durationHours: map['duration_hours'] == null
          ? null
          : _int(map['duration_hours']),
      eventType: _text(map['event_type']),
    );
  }
}

/// One row of the user's coin history.
class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.type,
    required this.category,
    required this.title,
    required this.status,
    required this.isCredit,
    required this.coinAmount,
    required this.balanceAfter,
    required this.createdAt,
    this.notes,
    this.counterparty,
    this.service,
    this.invoice,
  });

  final String id;

  /// The ledger type: topup, session_hold, session_refund, booking_hold, ...
  final String type;

  /// What it was for: topup, voucher, chat, telephone, video, meet,
  /// adjustment.
  final String category;
  final String title;

  /// success, held, paid or refunded.
  final String status;
  final bool isCredit;
  final int coinAmount;
  final int balanceAfter;
  final DateTime createdAt;
  final String? notes;
  final WalletCounterparty? counterparty;
  final WalletService? service;
  final WalletInvoice? invoice;

  bool get isTopup => category == 'topup' || category == 'voucher';

  /// Coins with their sign, e.g. "+500" or "-120".
  int get signedAmount => isCredit ? coinAmount : -coinAmount;

  static WalletTransaction fromJson(Map<String, dynamic> json) {
    final type = _text(json['transaction_type']) ?? '';
    return WalletTransaction(
      id: _text(json['id']) ?? '',
      type: type,
      category: _text(json['category']) ?? _categoryFromType(type),
      title:
          _text(json['title']) ??
          _text(json['notes']) ??
          tr('Transaction', 'Transaksi'),
      status: _text(json['status']) ?? 'success',
      isCredit: json['direction']?.toString() == 'credit',
      coinAmount: _int(json['coin_amount']).abs(),
      balanceAfter: _int(json['balance_after']),
      createdAt: _date(json['created_at']) ?? DateTime.now(),
      notes: _text(json['notes']),
      counterparty: WalletCounterparty.fromJson(json['counterparty']),
      service: WalletService.fromJson(json['service']),
      invoice: WalletInvoice.fromJson(json['invoice']),
    );
  }

  /// For an older server that does not send `category`.
  static String _categoryFromType(String type) => switch (type) {
    'topup' => 'topup',
    'voucher_claim' => 'voucher',
    'booking_hold' || 'booking_refund' => 'meet',
    'session_hold' || 'session_refund' || 'transfer_to_talent' => 'telephone',
    _ => 'adjustment',
  };
}

class WalletHistory {
  const WalletHistory({
    required this.transactions,
    required this.availableCoins,
    required this.heldCoins,
  });

  final List<WalletTransaction> transactions;
  final int? availableCoins;
  final int? heldCoins;

  int get totalTopUp => transactions
      .where((item) => item.isTopup && item.isCredit)
      .fold(0, (sum, item) => sum + item.coinAmount);

  /// Coins that went to talents: holds and transfers minus what came back.
  int get totalSpent {
    var spent = 0;
    for (final item in transactions.where((item) => !item.isTopup)) {
      if (item.category == 'adjustment') {
        continue;
      }
      spent += item.isCredit ? -item.coinAmount : item.coinAmount;
    }
    return spent < 0 ? 0 : spent;
  }

  static WalletHistory fromJson(Object? decoded) {
    final map = _map(decoded) ?? const <String, dynamic>{};
    final rows = map['data'];
    final meta = _map(map['meta']);
    return WalletHistory(
      transactions: [
        if (rows is List)
          for (final row in rows)
            if (row is Map) WalletTransaction.fromJson(Map.from(row)),
      ],
      availableCoins: meta == null || meta['available_coin_balance'] == null
          ? null
          : _int(meta['available_coin_balance']),
      heldCoins: meta == null || meta['pending_coin_balance'] == null
          ? null
          : _int(meta['pending_coin_balance']),
    );
  }
}

class WalletHistoryService {
  WalletHistoryService._();

  static Future<WalletHistory> getUserHistory() async {
    final decoded = await ApiClient.getJson('/wallets/user/transactions');
    return WalletHistory.fromJson(decoded);
  }
}
