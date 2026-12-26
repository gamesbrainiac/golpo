import 'package:material_ui/material_ui.dart';

/// The height of one line of text in [style] (merged into the surrounding
/// default style, as a `Text` does) at the text scale of [context].
///
/// A row that has to be a fixed height (a grid cell, a list item extent) takes
/// its height from this, not from `textScaler.scale(someRowHeight)`: Android
/// scales a 14 point size by almost twice the font size setting but a 76 point
/// size by far less, so a scaled row height is shorter than the text in it.
double lineHeightOf(BuildContext context, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'Ag',
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height.ceilToDouble();
}

/// The height of a list row that is a fixed extent (a lazy list of thousands
/// of rows needs one, for speed and to scroll to a row without laying out the
/// ones before it): [base] at the default text scale, grown with the text
/// scale, and never less than [content], the height of the row's own text
/// (from [lineHeightOf]) with its padding.
///
/// The extent is computed once per list from the measured text, so the offset
/// of row `i` is `i * extent` and a jump to the current row stays exact.
double fixedRowExtent(BuildContext context, double base, double content) {
  final scaled = MediaQuery.textScalerOf(context).scale(base);
  var extent = base;
  if (scaled > extent) extent = scaled;
  if (content > extent) extent = content;
  return extent;
}

/// The width of [text] on one line in [style] at the text scale of [context].
double textWidthOf(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// How many characters of [text] a single line of [width] keeps in [style]
/// when the rest is cut to an ellipsis (what a `Text` with `maxLines: 1` and
/// `TextOverflow.ellipsis` shows); all of them when the text fits whole.
int charactersThatFit(
  BuildContext context,
  String text,
  TextStyle? style,
  double width,
) {
  if (textWidthOf(context, text, style) <= width) return text.length;
  // An emoji is two code units: a cut between them is not valid text.
  int whole(int end) {
    final last = end > 0 ? text.codeUnitAt(end - 1) : 0;
    return last >= 0xD800 && last <= 0xDBFF ? end - 1 : end;
  }

  var low = 0;
  var high = text.length;
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (textWidthOf(context, '${text.substring(0, whole(mid))}…', style) <=
        width) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return whole(low);
}
