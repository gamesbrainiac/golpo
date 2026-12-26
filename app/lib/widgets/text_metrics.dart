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
