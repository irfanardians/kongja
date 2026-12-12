import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/app_open_ad_service.dart';

/// Shows Kongja's own ad over the app once each time the app is opened.
///
/// The picture (PNG or JPG) fits the phone screen. It closes by itself,
/// with "Close", or with a tap; a tap on the picture opens the ad's link
/// first when it has one.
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
        pageBuilder: (_, _, _) => AppOpenAdView(
          image: image,
          durationSeconds: ad.durationSeconds,
          linkUrl: ad.linkUrl,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// Opens [uri] outside the app (browser, or the app that owns the link).
Future<void> openAdLink(Uri uri) async {
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // No app could open it; the ad still closes.
  }
}

/// The ad itself: the picture fitted to the screen and a "Close" countdown.
class AppOpenAdView extends StatefulWidget {
  const AppOpenAdView({
    super.key,
    required this.image,
    required this.durationSeconds,
    this.linkUrl = '',
    this.openLink = openAdLink,
  });

  final ImageProvider image;
  final int durationSeconds;

  /// Opened by a tap on the picture; empty: that tap closes the ad.
  final String linkUrl;

  final Future<void> Function(Uri uri) openLink;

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

  /// With a link: open it and close the ad. Without: only close.
  void _tapPicture() {
    final uri = Uri.tryParse(widget.linkUrl);
    if (widget.linkUrl.isNotEmpty && uri != null) {
      widget.openLink(uri);
    }
    _close();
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
            // No frame: the whole picture, as big as the phone allows.
            // Scaled up or down to fit; only the picture itself takes the
            // tap that opens the link, the dim edges around it close.
            Positioned.fill(
              child: FittedBox(
                fit: BoxFit.contain,
                child: GestureDetector(
                  onTap: _tapPicture,
                  child: Image(
                    key: const Key('app-open-ad-image'),
                    image: widget.image,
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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.close_rounded, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      '${tr('Close', 'Tutup')} · $_left',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
