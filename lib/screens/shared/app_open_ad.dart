import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/app_open_ad_service.dart';

/// Shows Kongja's own ad over the app once each time the app is opened.
///
/// The picture is a PNG with a clear background, so it floats over the
/// dimmed home screen. It closes by itself, with "Skip", or with a tap
/// outside the picture.
class AppOpenAds {
  AppOpenAds._();

  static bool _triedThisLaunch = false;

  /// Lets tests start again.
  @visibleForTesting
  static void resetForTest() => _triedThisLaunch = false;

  /// Once per launch: asks the server and shows the ad if there is one.
  static Future<void> maybeShow(
    BuildContext context, {
    Future<AppOpenAdData?> Function() fetch = AppOpenAdService.fetchCurrent,
    Future<void> Function(String adId) markShown = AppOpenAdService.markShown,
  }) async {
    if (_triedThisLaunch) {
      return;
    }
    _triedThisLaunch = true;
    final ad = await fetch();
    if (ad == null || !context.mounted) {
      return;
    }
    // Only show it once the picture is here, never half loaded.
    final image = NetworkImage(ad.imageUrl);
    var loaded = true;
    await precacheImage(
      image,
      context,
      onError: (_, _) => loaded = false,
    ).timeout(const Duration(seconds: 4), onTimeout: () => loaded = false);
    if (!loaded || !context.mounted) {
      return;
    }
    await markShown(ad.id);
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) =>
            AppOpenAdView(image: image, durationSeconds: ad.durationSeconds),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// The ad itself: the picture in the middle and a "Skip" countdown.
class AppOpenAdView extends StatefulWidget {
  const AppOpenAdView({
    super.key,
    required this.image,
    required this.durationSeconds,
  });

  final ImageProvider image;
  final int durationSeconds;

  @override
  State<AppOpenAdView> createState() => _AppOpenAdViewState();
}

class _AppOpenAdViewState extends State<AppOpenAdView> {
  late int _left = widget.durationSeconds;
  Timer? _timer;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left <= 1) {
        _close();
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _close() {
    _timer?.cancel();
    if (_closed || !mounted) {
      return;
    }
    _closed = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.72),
      child: SafeArea(
        child: Stack(
          children: [
            // A tap anywhere outside the picture closes the ad.
            Positioned.fill(
              child: GestureDetector(
                key: const Key('app-open-ad-outside'),
                behavior: HitTestBehavior.opaque,
                onTap: _close,
              ),
            ),
            // No frame: only the picture, its clear parts show the app.
            Center(
              child: FractionallySizedBox(
                widthFactor: 0.88,
                heightFactor: 0.8,
                child: Center(
                  child: GestureDetector(
                    // A tap on the picture itself keeps it open.
                    onTap: () {},
                    child: Image(
                      key: const Key('app-open-ad-image'),
                      image: widget.image,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: TextButton(
                key: const Key('app-open-ad-skip'),
                onPressed: _close,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.black.withValues(alpha: 0.45),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  '${tr('Skip', 'Lewati')} · $_left',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
