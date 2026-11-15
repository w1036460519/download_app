import 'package:flutter/widgets.dart';

/// 文字放不下时省略中间，朗读时仍使用完整名称。
class MiddleEllipsisText extends StatelessWidget {
  const MiddleEllipsisText(this.text, {super.key, required this.style, this.maxLines = 1}) : assert(maxLines > 0);

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final TextDirection direction = Directionality.of(context);
        final TextScaler scaler = MediaQuery.textScalerOf(context);
        final Locale? locale = Localizations.maybeLocaleOf(context);
        final TextStyle effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
        final TextPainter painter = TextPainter(
          textDirection: direction,
          textScaler: scaler,
          locale: locale,
          maxLines: maxLines,
          ellipsis: '…',
        );
        bool fits(String value) {
          painter.text = TextSpan(text: value, style: effectiveStyle);
          painter.layout(maxWidth: constraints.maxWidth);
          return !painter.didExceedMaxLines;
        }

        String display = text;
        try {
          if (constraints.hasBoundedWidth && !fits(text)) {
            final List<String> characters = text.characters.toList();
            int low = 1;
            int high = characters.length - 1;
            display = '…';
            // 尽量保留首尾字符，字符簇拆分可避免截断 emoji。
            while (low <= high) {
              final int count = (low + high) ~/ 2;
              final int tail = (count + 1) ~/ 2;
              final String candidate =
                  '${characters.take(count - tail).join()}…${characters.skip(characters.length - tail).join()}';
              if (fits(candidate)) {
                display = candidate;
                low = count + 1;
              } else {
                high = count - 1;
              }
            }
          }
        } finally {
          painter.dispose();
        }

        return Text(
          display,
          semanticsLabel: text,
          style: style,
          maxLines: maxLines,
          softWrap: maxLines > 1,
          overflow: TextOverflow.clip,
          locale: locale,
          textScaler: scaler,
        );
      },
    );
  }
}
