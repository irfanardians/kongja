import 'package:flutter/material.dart';

/// Skeleton loading with a shimmer: grey shapes in the place of the content
/// that is still on its way, with a light sweep moving across them. Used for
/// every wait on data; spinners stay only inside buttons that are busy.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.dark = false});

  final Widget child;

  /// For dark screens (video call, dark cards).
  final bool dark;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.dark
        ? const Color(0x33FFFFFF)
        : const Color(0xFFE9E3DC);
    final highlight = widget.dark
        ? const Color(0x66FFFFFF)
        : const Color(0xFFF7F3EF);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value * 3 - 1; // sweep from -1 to 2
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [base, highlight, base],
            stops: [
              (t - 0.3).clamp(0.0, 1.0),
              t.clamp(0.0, 1.0),
              (t + 0.3).clamp(0.0, 1.0),
            ],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

/// One grey shape. Put it inside a [Shimmer].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 12,
    this.radius = 8,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: circle ? height : width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// A list of rows (avatar + two lines), for message lists, favourites,
/// history and the like.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.rows = 6,
    this.avatar = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.dark = false,
  });

  final int rows;
  final bool avatar;
  final EdgeInsetsGeometry padding;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      dark: dark,
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          children: [
            for (var i = 0; i < rows; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    if (avatar) ...[
                      const SkeletonBox(height: 48, circle: true),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FractionallySizedBox(
                            widthFactor: i.isEven ? 0.55 : 0.4,
                            child: const SkeletonBox(height: 13),
                          ),
                          const SizedBox(height: 8),
                          FractionallySizedBox(
                            widthFactor: i.isEven ? 0.85 : 0.7,
                            child: const SkeletonBox(height: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Chat bubbles on both sides, while a conversation loads.
class SkeletonChat extends StatelessWidget {
  const SkeletonChat({super.key});

  @override
  Widget build(BuildContext context) {
    const widths = [0.55, 0.4, 0.65, 0.35, 0.5, 0.6];
    return Shimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < widths.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Align(
                  alignment: i.isEven
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: widths[i],
                    child: SkeletonBox(
                      height: i % 3 == 0 ? 56 : 38,
                      radius: 16,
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

/// A few lines of text, for a card or a section whose data is on its way.
class SkeletonLines extends StatelessWidget {
  const SkeletonLines({
    super.key,
    this.lines = 3,
    this.dark = false,
    this.lineHeight = 12,
  });

  final int lines;
  final bool dark;
  final double lineHeight;

  @override
  Widget build(BuildContext context) {
    const factors = [0.9, 0.7, 0.8, 0.5, 0.65];
    return Shimmer(
      dark: dark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lines; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            FractionallySizedBox(
              widthFactor: factors[i % factors.length],
              child: SkeletonBox(height: lineHeight),
            ),
          ],
        ],
      ),
    );
  }
}

/// A filled block (an image or a chart that is loading).
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, this.dark = false, this.radius = 0});

  final bool dark;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      dark: dark,
      child: SizedBox.expand(child: SkeletonBox(radius: radius)),
    );
  }
}

/// Pull to refresh that shows shimmer instead of a spinner: while the data
/// loads again from the server, [skeleton] covers the content.
class SkeletonRefresh extends StatefulWidget {
  const SkeletonRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.skeleton = const SkeletonList(),
    this.background = Colors.white,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final Widget skeleton;
  final Color background;

  @override
  State<SkeletonRefresh> createState() => _SkeletonRefreshState();
}

class _SkeletonRefreshState extends State<SkeletonRefresh> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          // The pull still works; the shimmer below is what shows.
          color: Colors.transparent,
          backgroundColor: Colors.transparent,
          elevation: 0,
          onRefresh: _refresh,
          child: widget.child,
        ),
        if (_refreshing)
          Positioned.fill(
            child: AbsorbPointer(
              child: ColoredBox(
                color: widget.background,
                child: widget.skeleton,
              ),
            ),
          ),
      ],
    );
  }
}

/// A whole page loading again: a header block and a few cards.
class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonBox(height: 140, radius: 24),
            const SizedBox(height: 20),
            const FractionallySizedBox(
              widthFactor: 0.5,
              child: SkeletonBox(height: 18),
            ),
            const SizedBox(height: 14),
            Row(
              children: const [
                Expanded(child: SkeletonBox(height: 72, radius: 16)),
                SizedBox(width: 12),
                Expanded(child: SkeletonBox(height: 72, radius: 16)),
              ],
            ),
            const SizedBox(height: 20),
            for (var i = 0; i < 3; i++) ...[
              const SkeletonBox(height: 96, radius: 18),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    );
  }
}
