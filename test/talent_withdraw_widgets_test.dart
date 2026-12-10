import 'package:kongja/screens/shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/api_client.dart';
import 'package:kongja/core/services/talent_payout_service.dart';
import 'package:kongja/screens/talent/talent_withdraw_widgets.dart';

const _bca = PayoutAccount(
  id: 'a1',
  method: 'bank',
  providerName: 'BCA',
  accountHolderName: 'Talent Satu',
  accountNumber: '•••• 7890',
  isDefault: true,
);

class _Fake {
  List<PayoutAccount> accounts = [];
  List<WithdrawRequestItem> withdraws = [];
  final added = <Map<String, String>>[];
  final removed = <String>[];
  final cancelled = <String>[];
  ({int coins, String accountId})? asked;
  Object? withdrawError;

  TalentPayoutActions get actions => TalentPayoutActions(
    listAccounts: () async => accounts,
    addAccount:
        ({
          required String method,
          required String providerName,
          required String accountHolderName,
          required String accountNumber,
          bool isDefault = false,
        }) async {
          added.add({
            'method': method,
            'provider': providerName,
            'holder': accountHolderName,
            'number': accountNumber,
          });
          final account = PayoutAccount(
            id: 'new',
            method: method,
            providerName: providerName,
            accountHolderName: accountHolderName,
            accountNumber:
                '•••• ${accountNumber.substring(accountNumber.length - 4)}',
            isDefault: accounts.isEmpty,
          );
          accounts = [...accounts, account];
          return account;
        },
    removeAccount: (id) async {
      removed.add(id);
      accounts = accounts.where((a) => a.id != id).toList();
    },
    withdraw:
        ({required int coinAmount, required String payoutAccountId}) async {
          if (withdrawError != null) {
            throw withdrawError!;
          }
          asked = (coins: coinAmount, accountId: payoutAccountId);
          return WithdrawRequestItem(
            id: 'w1',
            coinAmount: coinAmount,
            status: 'pending',
            payoutAccount: accounts.firstWhere((a) => a.id == payoutAccountId),
          );
        },
    listWithdraws: () async => withdraws,
    cancelWithdraw: (id) async {
      cancelled.add(id);
      withdraws = [
        for (final item in withdraws)
          item.id == id
              ? WithdrawRequestItem(
                  id: item.id,
                  coinAmount: item.coinAmount,
                  status: 'cancelled',
                  payoutAccount: item.payoutAccount,
                )
              : item,
      ];
    },
  );
}

Future<WithdrawRequestItem?> _pumpForm(
  WidgetTester tester,
  _Fake fake, {
  int available = 600,
}) async {
  WithdrawRequestItem? popped;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                popped = await Navigator.push<WithdrawRequestItem>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      body: SingleChildScrollView(
                        child: TalentWithdrawForm(
                          availableCoins: available,
                          actions: fake.actions,
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

void main() {
  testWidgets('asks to add an account before a withdraw', (tester) async {
    final fake = _Fake();
    await _pumpForm(tester, fake);
    expect(find.textContaining('Belum ada rekening'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('withdraw-amount')), '100');
    await tester.tap(find.byKey(const Key('withdraw-submit')));
    await tester.pump();
    expect(find.text('Tambahkan rekening tujuan dulu.'), findsOneWidget);
    expect(fake.asked, isNull);

    // Adding: a card-like number with letters is refused before sending.
    await tester.tap(find.byKey(const Key('payout-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payout-provider')), 'BCA');
    await tester.enterText(find.byKey(const Key('payout-holder')), 'Talent');
    await tester.enterText(find.byKey(const Key('payout-number')), '12ab');
    await tester.tap(find.byKey(const Key('payout-save')));
    await tester.pump();
    expect(find.byKey(const Key('payout-error')), findsOneWidget);
    expect(fake.added, isEmpty);

    await tester.enterText(
      find.byKey(const Key('payout-number')),
      '1234 5678 90',
    );
    await tester.tap(find.byKey(const Key('payout-save')));
    await tester.pumpAndSettle();
    expect(fake.added.single['number'], '1234567890');
    expect(find.text('BCA • •••• 7890'), findsOneWidget);

    await tester.tap(find.byKey(const Key('withdraw-submit')));
    await tester.pumpAndSettle();
    expect(fake.asked, (coins: 100, accountId: 'new'));
  });

  testWidgets('withdraws to the chosen account, never above the balance', (
    tester,
  ) async {
    final fake = _Fake()
      ..accounts = [
        _bca,
        const PayoutAccount(
          id: 'a2',
          method: 'ewallet',
          providerName: 'DANA',
          accountHolderName: 'Talent Satu',
          accountNumber: '•••• 2211',
          isDefault: false,
        ),
      ];
    await _pumpForm(tester, fake);

    await tester.enterText(find.byKey(const Key('withdraw-amount')), '700');
    await tester.tap(find.byKey(const Key('withdraw-submit')));
    await tester.pump();
    expect(find.text('Saldo kamu hanya 600 koin.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('withdraw-all')));
    await tester.tap(find.byKey(const Key('payout-account-a2')));
    await tester.pump();

    // A server refusal is shown, and the form stays.
    fake.withdrawError = ApiClientException('Saldo koin tidak cukup.');
    await tester.tap(find.byKey(const Key('withdraw-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Saldo koin tidak cukup.'), findsOneWidget);

    fake.withdrawError = null;
    await tester.tap(find.byKey(const Key('withdraw-submit')));
    await tester.pumpAndSettle();
    expect(fake.asked, (coins: 600, accountId: 'a2'));
    expect(find.byType(TalentWithdrawForm), findsNothing);
  });

  testWidgets('removes an account after confirming', (tester) async {
    final fake = _Fake()..accounts = [_bca];
    await _pumpForm(tester, fake);
    await tester.tap(find.byKey(const Key('payout-remove-a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('payout-remove-confirm')));
    await tester.pumpAndSettle();
    expect(fake.removed, ['a1']);
    expect(find.textContaining('Belum ada rekening'), findsOneWidget);
  });

  testWidgets('lists withdraws and cancels a waiting one', (tester) async {
    var changed = 0;
    final fake = _Fake()
      ..withdraws = [
        const WithdrawRequestItem(
          id: 'w1',
          coinAmount: 500,
          status: 'pending',
          payoutAccount: _bca,
        ),
        const WithdrawRequestItem(
          id: 'w0',
          coinAmount: 200,
          status: 'rejected',
          payoutAccount: _bca,
          decisionNote: 'Nama tidak cocok',
        ),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TalentWithdrawHistory(
              actions: fake.actions,
              onChanged: () => changed++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinText && w.data == 'Sedang diproses: 🪙 500',
      ),
      findsOneWidget,
    );
    expect(find.text('Catatan: Nama tidak cocok'), findsOneWidget);
    expect(find.byKey(const Key('withdraw-cancel-w0')), findsNothing);

    await tester.tap(find.byKey(const Key('withdraw-cancel-w1')));
    await tester.pumpAndSettle();
    expect(fake.cancelled, ['w1']);
    expect(changed, 1);
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinText && w.data == 'Sedang diproses: 🪙 0',
      ),
      findsOneWidget,
    );
  });

  test('maps server errors to Indonesian', () {
    expect(
      TalentPayoutService.errorMessage(
        400,
        'Talent wallet balance is not sufficient',
      ),
      'Saldo koin tidak cukup.',
    );
    expect(
      TalentPayoutService.errorMessage(
        404,
        'Rekening pencairan tidak ditemukan.',
      ),
      'Rekening pencairan tidak ditemukan.',
    );
    expect(
      TalentPayoutService.errorMessage(
        400,
        'coin_amount must not be less than 1',
      ),
      'Data belum lengkap atau tidak valid.',
    );
  });
}
