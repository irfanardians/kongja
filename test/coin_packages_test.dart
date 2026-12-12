import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/coin_package_service.dart';
import 'package:kongja/screens/user/topup_screen.dart';

CoinPackageData _pack(Map<String, Object?> fields) => CoinPackageData.fromJson({
  'id': 'p1',
  'coin_amount': 1000,
  'currency': 'IDR',
  'price': 100000,
  'final_price': 100000,
  'discount_type': 'none',
  'discount_percent': 0,
  'label': null,
  ...fields,
})!;

void main() {
  group('formatMoney', () {
    test('rupiah without decimals, dots between thousands', () {
      expect(formatMoney(100000, 'IDR'), 'Rp100.000');
      expect(formatMoney(2300000, 'IDR'), 'Rp2.300.000');
      expect(formatMoney(500, 'IDR'), 'Rp500');
    });

    test('other currencies with cents', () {
      expect(formatMoney(1234.5, 'USD'), 'USD 1,234.50');
    });

    test('groupDigits', () {
      expect(groupDigits(1000), '1.000');
      expect(groupDigits(25), '25');
    });
  });

  group('CoinPackageData.fromJson', () {
    test('reads the server package, prices may be text', () {
      final pack = _pack({
        'price': '100000.00',
        'final_price': '90000',
        'discount_type': 'percent',
        'discount_percent': 10,
        'label': ' Terlaris ',
      });
      expect(pack.coins, 1000);
      expect(pack.price, 100000);
      expect(pack.finalPrice, 90000);
      expect(pack.discountType, CoinDiscountType.percent);
      expect(pack.hasDiscount, isTrue);
      expect(pack.label, 'Terlaris');
    });

    test('skips broken rows', () {
      expect(CoinPackageData.fromJson({'coin_amount': 0}), isNull);
      expect(CoinPackageData.fromJson('x'), isNull);
    });
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    List<CoinPackageData> packages, {
    void Function(CoinPackageData)? onPay,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TopUpScreen(
          loadPackages: () async => packages,
          onChoosePayment: (_, pack) => onPay?.call(pack),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('percent discount: old price struck, OFF badge, new price', (
    tester,
  ) async {
    CoinPackageData? paid;
    await pumpScreen(tester, [
      _pack({
        'final_price': 90000,
        'discount_type': 'percent',
        'discount_percent': 10,
      }),
    ], onPay: (pack) => paid = pack);

    expect(find.text('OFF 10%'), findsOneWidget);
    expect(find.text('Rp90.000'), findsOneWidget);
    final old = tester.widget<Text>(find.text('Rp100.000'));
    expect(old.style?.decoration, TextDecoration.lineThrough);

    await tester.tap(find.byKey(const ValueKey('coin-package-p1')));
    await tester.pumpAndSettle();
    expect(find.byType(CoinPackageSheet), findsOneWidget);
    expect(find.text('1.000 koin'), findsOneWidget);
    expect(find.text('OFF 10%'), findsNWidgets(2));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('coin-package-final-price')))
          .data,
      'Rp90.000',
    );

    await tester.tap(find.byKey(const ValueKey('coin-package-choose-payment')));
    expect(paid?.id, 'p1');
  });

  testWidgets('amount discount: only the struck price, no OFF badge', (
    tester,
  ) async {
    await pumpScreen(tester, [
      _pack({
        'coin_amount': 2500,
        'price': 250000,
        'final_price': 230000,
        'discount_type': 'amount',
      }),
    ]);
    expect(find.textContaining('OFF'), findsNothing);
    expect(find.text('Rp250.000'), findsOneWidget);
    expect(find.text('Rp230.000'), findsOneWidget);
  });

  testWidgets('no discount: one price only', (tester) async {
    await pumpScreen(tester, [_pack({})]);
    expect(find.text('Rp100.000'), findsOneWidget);
    expect(find.textContaining('OFF'), findsNothing);
  });

  testWidgets('empty and failed loads say so and can retry', (tester) async {
    await pumpScreen(tester, []);
    expect(find.textContaining('Belum ada paket koin'), findsOneWidget);

    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TopUpScreen(
          key: const ValueKey('failing'),
          loadPackages: () async {
            calls += 1;
            throw Exception('offline');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Paket belum bisa dimuat'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
}
