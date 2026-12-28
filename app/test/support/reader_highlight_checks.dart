// What of the text is marked on screen (locate-by-listening task 6.10), read
// from the painter behind the words and not from what it was asked to paint.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';

Iterable<RenderReaderHighlight> _marked(WidgetTester tester) => tester
    .renderObjectList<RenderReaderHighlight>(
      find.byType(ReaderHighlightText, skipOffstage: false),
    )
    .where((mark) => mark.painted.isNotEmpty);

/// The words on the mark; one line for each paragraph. The space at which a
/// line is broken is not on it, and counts all the same. Null when nothing is
/// marked.
String? markedText(WidgetTester tester) {
  final parts = <String>[];
  for (final mark in _marked(tester)) {
    late RenderParagraph paragraph;
    void visit(RenderObject o) {
      if (o is RenderParagraph) {
        paragraph = o;
      } else {
        o.visitChildren(visit);
      }
    }

    mark.visitChildren(visit);
    final text = paragraph.text.toPlainText();
    final lines = mark.painted;
    final on = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      final marked = boxes.any(
        (b) => lines.any(
          (line) => line.contains(
            MatrixUtils.transformPoint(
              paragraph.getTransformTo(mark),
              b.toRect().center,
            ),
          ),
        ),
      );
      final space = text[i].trim().isEmpty && on.isNotEmpty;
      if (marked || space) on.write(text[i]);
    }
    parts.add(on.toString().replaceAll('\u200B', '').trim());
  }
  return parts.isEmpty ? null : parts.join('\n');
}

/// The lines of the mark on the screen.
List<Rect> markedLines(WidgetTester tester) => [
  for (final mark in _marked(tester))
    for (final line in mark.painted)
      MatrixUtils.transformRect(mark.getTransformTo(null), line),
];

/// How much of its colour the mark has, 0 to 1.
double markStrength(WidgetTester tester) {
  final marks = _marked(tester);
  if (marks.isEmpty) return 0;
  final mark = marks.first;
  return mark.paintedColor.a / mark.fullColor.a;
}
