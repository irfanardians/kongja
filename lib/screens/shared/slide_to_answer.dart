import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/l10n/app_language.dart';

/// Answer an incoming call by sliding the green phone up, so a call is never
/// picked up by an accidental tap in a pocket.
class SlideToAnswer extends StatefulWidget {
  const SlideToAnswer({
    super.key,
    required this.onAnswer,
    this.icon = Icons.call_rounded,
    this.onDarkBackground = true,
    this.height = 168,
  });

  /// Null while the answer cannot be sent (for example while busy).
  final VoidCallback? onAnswer;
  final IconData icon;
  final bool onDarkBackground;
  final double height;

  /// How far up (0 to 1 of the track) the knob must go to answer.
  static const double answerThreshold = 0.7;

  @override
  State<SlideToAnswer> createState() => _SlideToAnswerState();
}

class _SlideToAnswerState extends State<SlideToAnswer>
    with TickerProviderStateMixin {
  static const double _knobSize = 72;
  static const double _trackWidth = 84;

  /// 0 = resting at the bottom, 1 = at the top.
  double _progress = 0;
  bool _answered = false;

  late final AnimationController _hint = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  late final AnimationController _springBack =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 220),
      )..addListener(
        () => setState(
          () => _progress = _springBackFrom * (1 - _springBack.value),
        ),
      );
  double _springBackFrom = 0;

  double get _travel => widget.height - _knobSize - 12;

  @override
  void didUpdateWidget(covariant SlideToAnswer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The call went back to ringing (for example the answer failed).
    if (widget.onAnswer != null && oldWidget.onAnswer == null && _answered) {
      _answered = false;
      _release();
    }
  }

  @override
  void dispose() {
    _hint.dispose();
    _springBack.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails details) {
    if (_answered || widget.onAnswer == null) {
      return;
    }
    _springBack.stop();
    setState(() {
      _progress = (_progress - details.delta.dy / _travel).clamp(0.0, 1.0);
    });
  }

  void _end(DragEndDetails details) {
    if (_answered || widget.onAnswer == null) {
      return;
    }
    final flungUp = (details.primaryVelocity ?? 0) < -900 && _progress > 0.35;
    if (_progress >= SlideToAnswer.answerThreshold || flungUp) {
      setState(() {
        _answered = true;
        _progress = 1;
      });
      HapticFeedback.mediumImpact();
      widget.onAnswer?.call();
      return;
    }
    _release();
  }

  void _release() {
    _springBackFrom = _progress;
    _springBack.forward(from: 0);
  }

  void _showHint() {
    if (widget.onAnswer == null) {
      return;
    }
    HapticFeedback.selectionClick();
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Slide the green button up to answer',
              'Geser tombol hijau ke atas untuk mengangkat',
            ),
          ),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onAnswer != null;
    final foreground = widget.onDarkBackground
        ? Colors.white
        : const Color(0xFF231C18);
    return Semantics(
      button: true,
      label: tr('Answer call', 'Angkat panggilan'),
      hint: tr('Slide up', 'Geser ke atas'),
      onTap: enabled ? widget.onAnswer : null,
      child: SizedBox(
        width: _trackWidth,
        height: widget.height,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _drag,
          onVerticalDragEnd: _end,
          onTap: _showHint,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: foreground.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(_trackWidth / 2),
                    border: Border.all(
                      color: foreground.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ),
              // Chevrons that drift upward, fading as the knob rises.
              Positioned(
                top: 14,
                child: Opacity(
                  opacity: (1 - _progress * 1.6).clamp(0.0, 1.0),
                  child: AnimatedBuilder(
                    animation: _hint,
                    builder: (context, _) => Column(
                      children: [
                        for (var i = 0; i < 3; i++)
                          Icon(
                            Icons.keyboard_arrow_up_rounded,
                            size: 22,
                            color: foreground.withValues(
                              alpha: _chevronAlpha(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 6 + _progress * _travel,
                child: AnimatedBuilder(
                  animation: _hint,
                  builder: (context, child) => Transform.translate(
                    // A small hop now and then shows that it moves.
                    offset: Offset(
                      0,
                      enabled && _progress == 0 && !_answered
                          ? -6 * _hop(_hint.value)
                          : 0,
                    ),
                    child: child,
                  ),
                  child: Container(
                    width: _knobSize,
                    height: _knobSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: enabled
                          ? const Color(0xFF18B26A)
                          : const Color(0xFF8E9AA8),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFF18B26A,
                          ).withValues(alpha: enabled ? 0.45 : 0),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Icon(widget.icon, color: Colors.white, size: 32),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _chevronAlpha(int index) {
    // The top chevron lights up last, so the eye follows them upward.
    final phase = (_hint.value * 3 - (2 - index)).clamp(0.0, 1.0);
    return 0.25 + 0.6 * (1 - (phase - 0.5).abs() * 2);
  }

  static double _hop(double t) {
    if (t > 0.3) {
      return 0;
    }
    final x = t / 0.3;
    return 4 * x * (1 - x);
  }
}

/// The label under the slider, kept outside so each screen can place it.
class SlideToAnswerLabel extends StatelessWidget {
  const SlideToAnswerLabel({super.key, this.onDarkBackground = true});

  final bool onDarkBackground;

  @override
  Widget build(BuildContext context) {
    return Text(
      tr('Slide up to answer', 'Geser ke atas untuk mengangkat'),
      textAlign: TextAlign.center,
      style: TextStyle(
        color: onDarkBackground
            ? Colors.white.withValues(alpha: 0.85)
            : const Color(0xFF5A4C43),
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
