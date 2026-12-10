import 'package:kongja/screens/shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/api_client.dart';
import 'package:kongja/core/services/user_wallet_service.dart';
import 'package:kongja/screens/user/voucher_redeem_sheet.dart';

void main() {
  test('formats any typed or pasted code as four groups of four', () {
    expect(
      VoucherCodeFormatter.format('1234567890123456'),
      '1234 5678 9012 3456',
    );
    expect(
      VoucherCodeFormatter.format('1234-5678 9012.3456 99'),
      '1234 5678 9012 3456',
    );
    expect(VoucherCodeFormatter.format('12345'), '1234 5');
    expect(UserWalletService.voucherDigits('1234 5678'), '12345678');
  });

  test('explains each way a voucher can fail', () {
    expect(
      UserWalletService.voucherErrorMessage(404, 'Voucher was not found'),
      contains('tidak ditemukan'),
    );
    expect(
      UserWalletService.voucherErrorMessage(400, 'Voucher is no longer active'),
      contains('sudah dipakai'),
    );
    expect(
      UserWalletService.voucherErrorMessage(
        429,
        'Terlalu banyak kode voucher yang salah. Coba lagi dalam 12 menit.',
      ),
      contains('12 menit'),
    );
  });

  Future<List<String>> pumpSheet(
    WidgetTester tester,
    Future<VoucherClaimResult> Function(String code) claim,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoucherRedeemSheet(
            claim: (code) {
              sent.add(code);
              return claim(code);
            },
          ),
        ),
      ),
    );
    return sent;
  }

  FilledButton redeemButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Tukar'));

  testWidgets('redeems a full code and shows the coins and new balance', (
    tester,
  ) async {
    final sent = await pumpSheet(
      tester,
      (_) async =>
          const VoucherClaimResult(coinsAdded: 10000, newBalance: 12500),
    );

    await tester.enterText(find.byType(TextField), '123456789012345');
    await tester.pump();
    expect(redeemButton(tester).onPressed, isNull, reason: '15 digits only');

    await tester.enterText(find.byType(TextField), '1234567890123456');
    await tester.pump();
    expect(find.text('1234 5678 9012 3456'), findsOneWidget);
    await tester.tap(find.text('Tukar'));
    await tester.pumpAndSettle();

    expect(sent.single.replaceAll(' ', ''), '1234567890123456');
    expect(find.text('Voucher berhasil ditukar'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinText && w.data == '🪙 10.000 koin masuk ke saldomu',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((w) => w is CoinText && w.data == '🪙 12.500'),
      findsOneWidget,
    );
  });

  testWidgets('shows why a code was refused and lets the user try again', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      (_) async => throw const ApiClientException(
        'Kode voucher ini sudah dipakai atau tidak berlaku lagi.',
      ),
    );

    await tester.enterText(find.byType(TextField), '1234567890123456');
    await tester.pump();
    await tester.tap(find.text('Tukar'));
    await tester.pumpAndSettle();

    expect(
      find.text('Kode voucher ini sudah dipakai atau tidak berlaku lagi.'),
      findsOneWidget,
    );
    expect(redeemButton(tester).onPressed, isNotNull);
  });
}
