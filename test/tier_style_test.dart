import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/screens/shared/tier_style.dart';

void main() {
  test('every tier has a logo file, Star and Premium included', () {
    expect(TierStyle.all.keys, [
      'bronze',
      'silver',
      'gold',
      'platinum',
      'diamond',
      'star',
      'premium',
    ]);
    for (final style in TierStyle.all.values) {
      expect(File(style.asset).existsSync(), isTrue, reason: style.asset);
    }
  });

  test('reads tier names, old names and unknown ones', () {
    expect(TierStyle.of('Star'), TierStyle.star);
    expect(TierStyle.of(' PREMIUM '), TierStyle.premium);
    expect(TierStyle.of('vip'), TierStyle.diamond);
    expect(TierStyle.maybeOf('basic'), TierStyle.bronze);
    expect(TierStyle.maybeOf('unknown'), isNull);
    expect(TierStyle.of('unknown'), TierStyle.bronze);
  });

  test('each tier has its own Home theme, readable under white text', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    final headers = <String>{};
    for (final entry in TierStyle.all.entries) {
      final style = entry.value;
      expect(style.header.length, greaterThanOrEqualTo(2), reason: entry.key);
      // "Welcome back" starts on the left of the header.
      expect(
        contrast(style.header.first, Colors.white),
        greaterThanOrEqualTo(4.5),
        reason: entry.key,
      );
      headers.add(style.header.map((c) => c.toARGB32()).join(','));
    }
    expect(headers, hasLength(TierStyle.all.length));
    // Silver is metallic: a light shine fading to dark.
    expect(TierStyle.silver.gradient, const [
      Color(0xFFC9CFD6),
      Color(0xFF8A939E),
      Color(0xFF4A515B),
    ]);
  });
}
