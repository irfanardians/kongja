import 'package:flutter/material.dart';

/// Colours of one talent tier, taken from its logo in `lib/tier/`, so a
/// card, a label and the logo always match.
class TierStyle {
  const TierStyle({
    required this.asset,
    required this.gradient,
    required this.accent,
    required this.tint,
    required this.header,
    required this.page,
    required this.soft,
    required this.icon,
  });

  /// The tier logo.
  final String asset;

  /// Card background, light to dark. White text stays readable on it.
  final List<Color> gradient;

  /// The tier colour for text and borders on a white background.
  final Color accent;

  /// A pale background for a highlighted row of this tier.
  final Color tint;

  /// The talent Home theme of this tier: the header behind "Welcome back",
  /// dark at both ends with a lighter shine in the middle, so the white text
  /// on the left and the online switch on the right stay readable.
  final List<Color> header;

  /// The talent Home page background.
  final Color page;

  /// Small boxes and pills on the talent Home page.
  final Color soft;

  /// Icons on [soft].
  final Color icon;

  static const bronze = TierStyle(
    asset: 'lib/tier/bronze.PNG',
    gradient: [Color(0xFFB8733D), Color(0xFF5E3216)],
    accent: Color(0xFF9A5B2E),
    tint: Color(0xFFFBEFE5),
    header: [Color(0xFFB45309), Color(0xFFF59E42)],
    page: Color(0xFFFFF8E1),
    soft: Color(0xFFFFF3E0),
    icon: Color(0xFFB45309),
  );

  static const silver = TierStyle(
    asset: 'lib/tier/silver.PNG',
    // Metallic: a light shine fading to dark silver.
    gradient: [Color(0xFFC9CFD6), Color(0xFF8A939E), Color(0xFF4A515B)],
    accent: Color(0xFF5F6773),
    tint: Color(0xFFF1F3F6),
    header: [Color(0xFF3F4651), Color(0xFF8E97A2), Color(0xFF4E5662)],
    page: Color(0xFFF3F5F7),
    soft: Color(0xFFE7EBEF),
    icon: Color(0xFF5F6773),
  );

  static const gold = TierStyle(
    asset: 'lib/tier/gold.PNG',
    gradient: [Color(0xFFB07D12), Color(0xFF7A4E05)],
    accent: Color(0xFF94660A),
    tint: Color(0xFFFFF6DC),
    header: [Color(0xFF6E4604), Color(0xFFB9851A), Color(0xFF7A4E05)],
    page: Color(0xFFFFF8E6),
    soft: Color(0xFFFFEFC7),
    icon: Color(0xFF94660A),
  );

  static const platinum = TierStyle(
    asset: 'lib/tier/platinum.webp',
    gradient: [Color(0xFF2E95A3), Color(0xFF123F4A)],
    accent: Color(0xFF16808F),
    tint: Color(0xFFE6F7F9),
    header: [Color(0xFF123F4A), Color(0xFF2E95A3), Color(0xFF16505C)],
    page: Color(0xFFEEF8F9),
    soft: Color(0xFFD9F1F4),
    icon: Color(0xFF1F7480),
  );

  static const diamond = TierStyle(
    asset: 'lib/tier/diamond.webp',
    gradient: [Color(0xFF7B6CF2), Color(0xFF2E1A86)],
    accent: Color(0xFF5B3FD6),
    tint: Color(0xFFEFEBFF),
    header: [Color(0xFF2E1A86), Color(0xFF7B6CF2), Color(0xFF3A24A0)],
    page: Color(0xFFF4F1FF),
    soft: Color(0xFFE6E0FF),
    icon: Color(0xFF5B4BD8),
  );

  /// Above Diamond: a gold star in a silver ring.
  static const star = TierStyle(
    asset: 'lib/tier/star.webp',
    gradient: [Color(0xFFE8A317), Color(0xFF8A4B08)],
    accent: Color(0xFFB86E0B),
    tint: Color(0xFFFFF3D6),
    header: [Color(0xFF8A4B08), Color(0xFFE8A317), Color(0xFF9A560A)],
    page: Color(0xFFFFF7E6),
    soft: Color(0xFFFFEBC2),
    icon: Color(0xFFB86E0B),
  );

  /// The highest tier: a ruby "P" with a gold crown.
  static const premium = TierStyle(
    asset: 'lib/tier/premium.webp',
    gradient: [Color(0xFFD43A5C), Color(0xFF6E0F2A)],
    accent: Color(0xFFB3204A),
    tint: Color(0xFFFDE8EE),
    header: [Color(0xFF6E0F2A), Color(0xFFD43A5C), Color(0xFF7E1432)],
    page: Color(0xFFFFF1F4),
    soft: Color(0xFFFBDCE4),
    icon: Color(0xFFB3204A),
  );

  /// Every tier, lowest first.
  static const all = <String, TierStyle>{
    'bronze': bronze,
    'silver': silver,
    'gold': gold,
    'platinum': platinum,
    'diamond': diamond,
    'star': star,
    'premium': premium,
  };

  /// The style of a known tier name or level, or null. The old `basic` is
  /// Bronze; the old `vip` is Diamond.
  static TierStyle? maybeOf(String level) {
    final key = level.trim().toLowerCase();
    return all[switch (key) {
      'basic' => 'bronze',
      'vip' => 'diamond',
      _ => key,
    }];
  }

  /// The style for a tier name or level (`bronze`, `Gold`, ...). Unknown and
  /// the old `basic` are Bronze; the old `vip` is Diamond.
  static TierStyle of(String level) => maybeOf(level) ?? bronze;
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
