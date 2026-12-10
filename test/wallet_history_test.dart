import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/wallet_history_service.dart';
import 'package:kongja/screens/user/transaction_history_screen.dart';

Map<String, dynamic> _response() => {
  'data': [
    {
      'id': 'tx-call',
      'transaction_type': 'session_hold',
      'direction': 'debit',
      'coin_amount': 120,
      'balance_after': 380,
      'created_at': '2026-12-05T10:00:00.000Z',
      'category': 'video',
      'title': 'Video call dengan Nara',
      'status': 'paid',
      'counterparty': {
        'account_id': 'talent-1',
        'role': 'talent',
        'display_name': 'Nara',
        'avatar_url': null,
        'country_code': 'ID',
      },
      'service': {
        'type': 'video',
        'reference_id': 'room-1',
        'room_status': 'completed',
        'started_at': '2026-12-05T10:00:00.000Z',
        'ended_at': '2026-12-05T10:12:30.000Z',
      },
      'invoice': null,
    },
    {
      'id': 'tx-topup',
      'transaction_type': 'topup',
      'direction': 'credit',
      'coin_amount': 500,
      'balance_after': 500,
      'created_at': '2026-12-05T09:00:00.000Z',
      'category': 'topup',
      'title': 'Top up 500 koin',
      'status': 'success',
      'counterparty': null,
      'service': null,
      'invoice': {
        'invoice_number': 'INV-20261205-ABCDEF12',
        'coin_amount': 500,
        'exchange_rate': 100,
        'price_amount': 50000,
        'currency': 'IDR',
        'payment_method': null,
        'paid_at': '2026-12-05T09:00:00.000Z',
      },
    },
    {
      'id': 'tx-refund',
      'transaction_type': 'session_refund',
      'direction': 'credit',
      'coin_amount': 20,
      'balance_after': 400,
      'created_at': '2026-12-04T09:00:00.000Z',
      'category': 'telephone',
      'title': 'Koin kembali · Telepon dengan Nara',
      'status': 'refunded',
    },
  ],
  'meta': {'available_coin_balance': 380, 'pending_coin_balance': 40},
};

void main() {
  test('reads the history with invoice, talent and totals', () {
    final history = WalletHistory.fromJson(_response());
    expect(history.availableCoins, 380);
    expect(history.heldCoins, 40);
    expect(history.totalTopUp, 500);
    expect(history.totalSpent, 100);

    final call = history.transactions.first;
    expect(call.isTopup, isFalse);
    expect(call.signedAmount, -120);
    expect(call.counterparty!.displayName, 'Nara');
    expect(call.service!.duration, const Duration(minutes: 12, seconds: 30));

    final topup = history.transactions[1];
    expect(topup.isTopup, isTrue);
    expect(topup.invoice!.invoiceNumber, 'INV-20261205-ABCDEF12');
    expect(topup.invoice!.priceAmount, 50000);
  });

  test('formats coins, rupiah and durations', () {
    expect(formatCoins(1250), '1.250');
    expect(formatCoins(1000000), '1.000.000');
    expect(formatRupiah(50000), 'Rp 50.000');
    expect(formatSessionDuration(const Duration(minutes: 65)), '1 jam 5 menit');
    expect(formatSessionDuration(const Duration(seconds: 45)), '45 detik');
    final now = DateTime(2026, 12, 5, 12);
    expect(historyDayLabel(DateTime(2026, 12, 5, 1), now), 'Hari ini');
    expect(historyDayLabel(DateTime(2026, 12, 4, 23), now), 'Kemarin');
    expect(historyDayLabel(DateTime(2026, 11, 2), now), '2 Nov 2026');
  });

  Future<void> pump(WidgetTester tester, WalletTransaction item) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TransactionDetailView(item: item)),
      ),
    );
  }

  testWidgets('a top up shows its invoice', (tester) async {
    final history = WalletHistory.fromJson(_response());
    await pump(tester, history.transactions[1]);
    expect(find.text('Faktur isi ulang'), findsOneWidget);
    expect(find.text('INV-20261205-ABCDEF12'), findsOneWidget);
    expect(find.text('Rp 50.000'), findsOneWidget);
    expect(find.text('Transaksi dengan talent'), findsNothing);
  });

  testWidgets('a call shows the talent it was with', (tester) async {
    final history = WalletHistory.fromJson(_response());
    await pump(tester, history.transactions.first);
    expect(find.text('Transaksi dengan talent'), findsOneWidget);
    expect(find.text('Nara'), findsOneWidget);
    expect(find.text('Panggilan video'), findsOneWidget);
    expect(find.text('12 menit'), findsOneWidget);
    expect(find.text('Dibayar ke talent'), findsWidgets);
  });
}
