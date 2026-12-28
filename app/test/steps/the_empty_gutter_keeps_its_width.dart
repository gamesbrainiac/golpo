import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

/// Usage: the empty gutter keeps its width
Future<void> theEmptyGutterKeepsItsWidth(WidgetTester tester) async {
  final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
  expect(gutter.width, readerGutterWidth);
  expect(
    find.descendant(
      of: find.byKey(readerGutterKey(0)),
      matching: find.byType(Widget),
    ),
    findsNothing,
  );
  final screen = Offset.zero & const Size(360, 640);
  expect(screen.contains(gutter.topLeft), isTrue);
  expect(screen.contains(gutter.bottomRight), isTrue);
}
