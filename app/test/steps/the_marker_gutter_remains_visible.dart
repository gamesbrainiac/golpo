import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the marker gutter remains visible
Future<void> theMarkerGutterRemainsVisible(WidgetTester tester) async {
  final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
  expect(gutter.width, readerGutterWidth);
  final screen = Offset.zero & const Size(360, 640);
  expect(screen.contains(gutter.topLeft), isTrue);
  expect(screen.contains(gutter.bottomRight), isTrue);
}
