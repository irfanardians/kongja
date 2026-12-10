import 'package:flutter/material.dart';

/// The Kongja coin, the one coin symbol used everywhere in the app.
class CoinIcon extends StatelessWidget {
  const CoinIcon({super.key, this.size = 18});

  final double size;

  static const String asset = 'assets/branding/coin.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
  }
}

/// A [Text] that draws every `🪙` in [data] as the Kongja coin image,
/// sized to the text. Takes the same common options as [Text].
class CoinText extends StatelessWidget {
  const CoinText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  static const String symbol = '🪙';

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  /// Spans for [text] with the coin image in place of each `🪙`.
  static List<InlineSpan> spansOf(String text, double fontSize) {
    final parts = text.split(symbol);
    final spans = <InlineSpan>[];
    for (var index = 0; index < parts.length; index++) {
      if (index > 0) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CoinIcon(size: fontSize * 1.15),
          ),
        );
      }
      if (parts[index].isNotEmpty) {
        spans.add(TextSpan(text: parts[index]));
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    if (!data.contains(symbol)) {
      return Text(
        data,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        softWrap: softWrap,
      );
    }
    final fontSize =
        DefaultTextStyle.of(context).style.merge(style).fontSize ?? 14;
    return Text.rich(
      TextSpan(children: spansOf(data, fontSize)),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      semanticsLabel: data.replaceAll(symbol, ''),
    );
  }
}
