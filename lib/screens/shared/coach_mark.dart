import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/app_language.dart';
import 'app_open_ad.dart';

/// How the highlighted control is used, shown as a small hint on it.
enum CoachGesture { none, tap, longPress }

/// One stop of a guided tour: the control to light up and what it does.
class CoachStep {
  const CoachStep({
    required this.targetId,
    required this.title,
    required this.body,
    this.gesture = CoachGesture.none,
  });

  /// The [CoachTarget.id] to light up.
  final String targetId;
  final String title;
  final String body;
  final CoachGesture gesture;
}

/// Marks a control a tour can point at. Wrapping changes nothing visible.
///
/// Targets register by id instead of using GlobalKeys, so the same widget
/// may appear on several screens without key clashes; the latest one shown
/// is the one lit up.
class CoachTarget extends StatefulWidget {
  const CoachTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<CoachTarget> createState() => _CoachTargetState();
}

class _CoachTargetState extends State<CoachTarget> {
  @override
  void initState() {
    super.initState();
    CoachMarks._targets[widget.id] = this;
  }

  @override
  void didUpdateWidget(covariant CoachTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      if (identical(CoachMarks._targets[oldWidget.id], this)) {
        CoachMarks._targets.remove(oldWidget.id);
      }
      CoachMarks._targets[widget.id] = this;
    }
  }

  @override
  void dispose() {
    if (identical(CoachMarks._targets[widget.id], this)) {
      CoachMarks._targets.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Guided tours shown the first time a screen is opened.
///
/// A tour can always be skipped. Finishing or skipping it marks it done on
/// this phone, so it is not shown again until asked from Settings.
class CoachMarks {
  CoachMarks._();

  static const userHomeTour = 'user_home_v1';
  static const talentHomeTour = 'talent_home_v1';

  static const _donePrefix = 'coach_tour_done_';

  static final Map<String, _CoachTargetState> _targets = {};

  /// Bumped when a tour is asked for again from Settings.
  static final ValueNotifier<int> replayRequests = ValueNotifier<int>(0);

  static bool _showing = false;

  static Future<bool> isDone(String tourId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('$_donePrefix$tourId') ?? false;
    } catch (_) {
      // No storage (e.g. tests): never block the screen with a tour.
      return true;
    }
  }

  static Future<void> markDone(String tourId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_donePrefix$tourId', true);
    } catch (_) {}
  }

  /// Shows the tour again next time its screen is opened, and tells an
  /// open screen to show it now.
  static Future<void> replay(String tourId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_donePrefix$tourId');
    } catch (_) {}
    replayRequests.value += 1;
  }

  /// Shows the tour unless it was finished or skipped before.
  static Future<void> showOnce(
    BuildContext context, {
    required String tourId,
    required List<CoachStep> steps,
  }) async {
    if (_showing || await isDone(tourId) || !context.mounted) {
      return;
    }
    final available = steps
        .where((step) => _targets[step.targetId]?.mounted ?? false)
        .toList();
    if (available.isEmpty) {
      return;
    }
    _showing = true;
    try {
      await Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierDismissible: false,
          transitionDuration: const Duration(milliseconds: 200),
          reverseTransitionDuration: const Duration(milliseconds: 160),
          pageBuilder: (_, _, _) => _CoachOverlay(steps: available),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    } finally {
      _showing = false;
      // Finished, skipped or closed with Back: all count as seen.
      await markDone(tourId);
    }
  }

  static Rect? _rectOf(String targetId) {
    final state = _targets[targetId];
    if (state == null || !state.mounted) {
      return null;
    }
    final box = state.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) {
      return null;
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }

  static Future<void> _bringIntoView(String targetId) async {
    final state = _targets[targetId];
    if (state == null || !state.mounted) {
      return;
    }
    if (Scrollable.maybeOf(state.context) == null) {
      return;
    }
    await Scrollable.ensureVisible(
      state.context,
      alignment: 0.4,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }
}

class _CoachOverlay extends StatefulWidget {
  const _CoachOverlay({required this.steps});

  final List<CoachStep> steps;

  @override
  State<_CoachOverlay> createState() => _CoachOverlayState();
}

class _CoachOverlayState extends State<_CoachOverlay> {
  int _index = 0;
  Rect? _hole;

  CoachStep get _step => widget.steps[_index];
  bool get _isLast => _index == widget.steps.length - 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus());
  }

  Future<void> _focus() async {
    await CoachMarks._bringIntoView(_step.targetId);
    if (!mounted) {
      return;
    }
    final rect = CoachMarks._rectOf(_step.targetId);
    if (rect == null) {
      // The control went away meanwhile: move on.
      _next();
      return;
    }
    setState(() => _hole = rect.inflate(6));
  }

  void _next() {
    if (_isLast) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _index += 1);
    _focus();
  }

  void _skip() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final hole = _hole;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Swallows taps so the screen below is not used mid-tour.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              // Plain dim until the first control is measured.
              child: hole == null
                  ? CustomPaint(
                      size: size,
                      painter: const _HolePainter(hole: null),
                    )
                  : TweenAnimationBuilder<Rect?>(
                      tween: RectTween(begin: hole, end: hole),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOut,
                      builder: (context, rect, _) => CustomPaint(
                        size: size,
                        painter: _HolePainter(hole: rect),
                      ),
                    ),
            ),
          ),
          if (hole != null && _step.gesture != CoachGesture.none)
            Positioned(
              left: hole.center.dx - 26,
              top: hole.center.dy - 26,
              child: IgnorePointer(
                child: _GestureHint(
                  key: ValueKey(_index),
                  gesture: _step.gesture,
                ),
              ),
            ),
          if (hole != null)
            _positionedCard(
              hole: hole,
              size: size,
              padding: padding,
              child: _card(),
            ),
        ],
      ),
    );
  }

  /// Below the control when it sits in the top half, otherwise above it.
  Widget _positionedCard({
    required Rect hole,
    required Size size,
    required EdgeInsets padding,
    required Widget child,
  }) {
    const gap = 14.0;
    final below = hole.center.dy < size.height / 2;
    return Positioned(
      left: 20,
      right: 20,
      top: below
          ? (hole.bottom + gap).clamp(padding.top + 12, size.height)
          : null,
      bottom: below
          ? null
          : (size.height - hole.top + gap).clamp(
              padding.bottom + 12,
              size.height,
            ),
      child: child,
    );
  }

  Widget _card() {
    const brown = Color(0xFF8B5A3C);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: Container(
        key: ValueKey(_index),
        padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_index + 1}/${widget.steps.length}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.black45,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _step.title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF3B2F27),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _step.body,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                color: Color(0xFF5C4D42),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (!_isLast)
                  TextButton(
                    onPressed: _skip,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.black54,
                    ),
                    child: Text(tr('Skip', 'Lewati')),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: _next,
                  style: FilledButton.styleFrom(backgroundColor: brown),
                  child: Text(
                    _isLast ? tr('Got it', 'Mengerti') : tr('Next', 'Lanjut'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Dims everything except a rounded window over the control.
class _HolePainter extends CustomPainter {
  const _HolePainter({required this.hole});

  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Path()..addRect(Offset.zero & size);
    final hole = this.hole;
    if (hole == null) {
      canvas.drawPath(screen, Paint()..color = const Color(0xB3000000));
      return;
    }
    final window = RRect.fromRectAndRadius(hole, const Radius.circular(16));
    final dimmed = Path.combine(
      PathOperation.difference,
      screen,
      Path()..addRRect(window),
    );
    canvas.drawPath(dimmed, Paint()..color = const Color(0xB3000000));
    canvas.drawRRect(
      window,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_HolePainter oldDelegate) => oldDelegate.hole != hole;
}

/// A pulsing finger with "Tap" or "Hold" over the control.
class _GestureHint extends StatefulWidget {
  const _GestureHint({super.key, required this.gesture});

  final CoachGesture gesture;

  @override
  State<_GestureHint> createState() => _GestureHintState();
}

class _GestureHintState extends State<_GestureHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: widget.gesture == CoachGesture.longPress ? 1600 : 1000,
    ),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hold = widget.gesture == CoachGesture.longPress;
    return SizedBox(
      width: 52,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = _controller.value;
              // Hold: press in and stay; tap: a quick press and release.
              final pressed = hold ? t > 0.15 && t < 0.8 : t > 0.3 && t < 0.5;
              return Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(
                        alpha: pressed ? 0.45 : 0.15,
                      ),
                    ),
                  ),
                  AnimatedScale(
                    scale: pressed ? 0.85 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: child,
                  ),
                ],
              );
            },
            child: const Icon(Icons.touch_app, color: Colors.white, size: 32),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              hold ? tr('Hold', 'Tahan') : tr('Tap', 'Ketuk'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Starts [tourId] on a home screen once it is ready, and again when asked
/// from Settings. Mix into the home screen's State.
mixin CoachTourStarter<T extends StatefulWidget> on State<T> {
  String get coachTourId;

  List<CoachStep> buildCoachSteps();

  /// Whether the screen is visible and its content is in place.
  bool get coachTourReady;

  bool _coachTourAttempted = false;

  @override
  void initState() {
    super.initState();
    CoachMarks.replayRequests.addListener(_onCoachReplay);
  }

  @override
  void dispose() {
    CoachMarks.replayRequests.removeListener(_onCoachReplay);
    super.dispose();
  }

  void _onCoachReplay() {
    _coachTourAttempted = false;
    // Let Settings close first.
    Future<void>.delayed(
      const Duration(milliseconds: 450),
      maybeStartCoachTour,
    );
  }

  /// Call whenever readiness may have changed (data loaded, tab shown).
  void maybeStartCoachTour() {
    if (_coachTourAttempted || !mounted || !coachTourReady) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    _coachTourAttempted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(_startTourOrAd());
    });
  }

  /// First time: the tour. Afterwards: Kongja's app-open ad, if there is
  /// one, once each time the app is opened.
  Future<void> _startTourOrAd() async {
    if (await CoachMarks.isDone(coachTourId)) {
      if (mounted) {
        await AppOpenAds.maybeShow(context);
      }
      return;
    }
    if (mounted) {
      await CoachMarks.showOnce(
        context,
        tourId: coachTourId,
        steps: buildCoachSteps(),
      );
    }
  }
}
