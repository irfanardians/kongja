import 'package:flutter/material.dart';

/// Colours of one talent tier, taken from its logo in `lib/tier/`, so a
/// card, a label and the logo always match.
class TierStyle {
  const TierStyle({
    required this.asset,
    required this.gradient,
    required this.accent,
    required this.tint,
  });

  /// The tier logo.
  final String asset;

  /// Card background, light to dark. White text stays readable on it.
  final List<Color> gradient;

  /// The tier colour for text and borders on a white background.
  final Color accent;

  /// A pale background for a highlighted row of this tier.
  final Color tint;

  static const bronze = TierStyle(
    asset: 'lib/tier/bronze.PNG',
    gradient: [Color(0xFFB8733D), Color(0xFF5E3216)],
    accent: Color(0xFF9A5B2E),
    tint: Color(0xFFFBEFE5),
  );

  static const silver = TierStyle(
    asset: 'lib/tier/silver.PNG',
    gradient: [Color(0xFF7E8794), Color(0xFF353B45)],
    accent: Color(0xFF5F6773),
    tint: Color(0xFFF1F3F6),
  );

  static const gold = TierStyle(
    asset: 'lib/tier/gold.PNG',
    gradient: [Color(0xFFB07D12), Color(0xFF7A4E05)],
    accent: Color(0xFF94660A),
    tint: Color(0xFFFFF6DC),
  );

  static const platinum = TierStyle(
    asset: 'lib/tier/platinum.PNG',
    gradient: [Color(0xFF2E95A3), Color(0xFF123F4A)],
    accent: Color(0xFF16808F),
    tint: Color(0xFFE6F7F9),
  );

  static const diamond = TierStyle(
    asset: 'lib/tier/diamond.PNG',
    gradient: [Color(0xFF7B6CF2), Color(0xFF2E1A86)],
    accent: Color(0xFF5B3FD6),
    tint: Color(0xFFEFEBFF),
  );

  /// The style for a tier name or level (`bronze`, `Gold`, ...). Unknown and
  /// the old `basic` are Bronze; the old `vip` is Diamond.
  static TierStyle of(String level) {
    switch (level.trim().toLowerCase()) {
      case 'silver':
        return silver;
      case 'gold':
        return gold;
      case 'platinum':
        return platinum;
      case 'diamond':
      case 'vip':
        return diamond;
      default:
        return bronze;
    }
  }
}

/// The tier logo at [size].
class TierLogo extends StatelessWidget {
  const TierLogo({super.key, required this.level, this.size = 28});

  final String level;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      TierStyle.of(level).asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
  }
}
