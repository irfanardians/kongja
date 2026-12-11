import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/app_open_ad_service.dart';
import 'package:kongja/screens/shared/app_open_ad.dart';

/// A 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);

Future<void> _openAd(WidgetTester tester, {int seconds = 3}) async {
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
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the ad counts down and closes by itself', (tester) async {
    await _openAd(tester, seconds: 3);
    expect(find.byKey(const Key('app-open-ad-image')), findsOneWidget);
    expect(find.text('Lewati · 3'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Lewati · 2'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
  });

  testWidgets('"Skip" closes the ad at once', (tester) async {
    await _openAd(tester, seconds: 10);
    await tester.tap(find.byKey(const Key('app-open-ad-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
  });

  testWidgets('a tap outside the picture closes it; on it does not', (
    tester,
  ) async {
    await _openAd(tester, seconds: 10);
    await tester.tap(find.byKey(const Key('app-open-ad-image')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsOneWidget);

    await tester.tapAt(const Offset(4, 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-open-ad-image')), findsNothing);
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
}
