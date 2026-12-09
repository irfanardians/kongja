import 'package:flutter/widgets.dart';

/// Hides the information around a running call so the screen stays calm:
/// after [hideAfter] without a touch, or at once with a tap on an empty spot.
/// A tap anywhere brings it back.
class CallChrome {
  CallChrome({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const Duration hideAfter = Duration(seconds: 5);

  final DateTime Function() _clock;
  late DateTime _lastTouch = _clock();
  bool _hiddenByTap = false;

  /// [canHide] is false while the call is not running (ringing, ended):
  /// then everything stays visible and the 5 seconds start over.
  bool isHidden({required bool canHide}) {
    if (!canHide) {
      _lastTouch = _clock();
      _hiddenByTap = false;
      return false;
    }
    return _hiddenByTap || _clock().difference(_lastTouch) >= hideAfter;
  }

  /// Any touch while it is visible keeps it visible for another 5 seconds.
  void touched({required bool canHide}) {
    if (!isHidden(canHide: canHide)) {
      _lastTouch = _clock();
    }
  }

  /// A tap on an empty spot: show it when hidden, hide it when shown.
  void tapped({required bool canHide}) {
    if (!canHide) {
      return;
    }
    if (isHidden(canHide: canHide)) {
      _hiddenByTap = false;
      _lastTouch = _clock();
    } else {
      _hiddenByTap = true;
    }
  }
}

/// Fades a part of the call screen out; hidden parts take no taps, so the
/// tap reaches the screen and shows everything again.
class CallChromeFade extends StatelessWidget {
  const CallChromeFade({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: child,
      ),
    );
  }
}

/// Wraps a call screen: counts touches and handles taps on empty spots.
class CallChromeArea extends StatelessWidget {
  const CallChromeArea({
    super.key,
    required this.chrome,
    required this.canHide,
    required this.onChanged,
    required this.child,
  });

  final CallChrome chrome;
  final bool canHide;

  /// Rebuild the screen.
  final VoidCallback onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => chrome.touched(canHide: canHide),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          chrome.tapped(canHide: canHide);
          onChanged();
        },
        child: child,
      ),
    );
  }
}
