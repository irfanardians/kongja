import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/app_open_ad_service.dart';
import 'package:kongja/screens/shared/app_open_ad.dart';

/// A valid 1x1 PNG (one red pixel).
final _png = Uint8List.fromList(const [
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  13,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  56,
  97,
  99,
  243,
  31,
  0,
  5,
  80,
  2,
  64,
  212,
  37,
  67,
  94,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
]);

Future<void> _openAd(
  WidgetTester tester, {
  int seconds = 3,
  String linkUrl = '',
  Future<void> Function(Uri uri)? openLink,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            PageRouteBuilder<void>(
              opaque: false,
              pageBuilder: (_, _, _) => AppOpenAdView(
                image: MemoryImage(_png),
                durationSeconds: seconds,
                linkUrl: linkUrl,
                openLink: openLink ?? (_) async {},
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  // The app only shows an ad once its picture is loaded; do the same.
  final context = tester.element(find.text('open'));
  await tester.runAsync(() => precacheImage(MemoryImage(_png), context));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the ad counts down and closes by itself', (tester) async {
    await _openAd(tester, seconds: 3);
    expect(find.byKey(const Key('app-open-ad-image')), findsOneWidget);
    expect(find.text('Tutup · 3'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Tutup · 2'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
  });

  testWidgets('"Close" closes the ad at once', (tester) async {
    await _openAd(tester, seconds: 10);
    await tester.tap(find.byKey(const Key('app-open-ad-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
  });

  testWidgets('the picture fits the phone screen', (tester) async {
    await _openAd(tester, seconds: 10);
    // The test screen is 800x600: the square picture grows to 600 high.
    final shown = tester.getRect(find.byKey(const Key('app-open-ad-image')));
    expect(shown.height, closeTo(600, 1));
    expect(shown.center.dx, closeTo(400, 1));
  });

  testWidgets('without a link, a tap on the picture closes it', (tester) async {
    final opened = <Uri>[];
    await _openAd(
      tester,
      seconds: 10,
      openLink: (uri) async => opened.add(uri),
    );
    await tester.tap(find.byKey(const Key('app-open-ad-image')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
    expect(opened, isEmpty);
  });

  testWidgets('with a link, a tap opens it and closes the ad', (tester) async {
    final opened = <Uri>[];
    await _openAd(
      tester,
      seconds: 10,
      linkUrl: 'https://kongja.site/event',
      openLink: (uri) async => opened.add(uri),
    );
    await tester.tap(find.byKey(const Key('app-open-ad-image')));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://kongja.site/event')]);
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
  });

  testWidgets('a tap beside the picture only closes it', (tester) async {
    final opened = <Uri>[];
    await _openAd(
      tester,
      seconds: 10,
      linkUrl: 'https://kongja.site/event',
      openLink: (uri) async => opened.add(uri),
    );
    await tester.tapAt(const Offset(4, 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
    expect(opened, isEmpty);
  });

  testWidgets('asks the server only once per launch', (tester) async {
    AppOpenAds.resetForTest();
    var asked = 0;
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    Future<AppOpenAdData?> none() async {
      asked++;
      return null;
    }

    await AppOpenAds.maybeShow(context, fetch: none);
    await AppOpenAds.maybeShow(context, fetch: none);
    expect(asked, 1);
    expect(find.byType(AppOpenAdView), findsNothing);
  });

  test('reads the server answer', () {
    expect(AppOpenAdData.fromJson(null), isNull);
    final ad = AppOpenAdData.fromJson({
      'id': 'ad-1',
      'image_url': 'https://cdn.example.com/ad.png',
      'duration_seconds': 99,
    });
    expect(ad?.imageUrl, 'https://cdn.example.com/ad.png');
    expect(ad?.durationSeconds, 15);
  });

  test('only web links are kept', () {
    expect(webLink('https://kongja.site/event'), 'https://kongja.site/event');
    expect(webLink('http://example.com'), 'http://example.com');
    expect(webLink(null), '');
    expect(webLink('javascript:alert(1)'), '');
    expect(webLink('intent://scan#Intent;end'), '');
    expect(webLink('kongja.site'), '');
    final ad = AppOpenAdData.fromJson({
      'id': 'ad-2',
      'image_url': 'https://cdn.example.com/ad.jpg',
      'link_url': 'https://kongja.site/promo',
    });
    expect(ad?.linkUrl, 'https://kongja.site/promo');
  });
}
