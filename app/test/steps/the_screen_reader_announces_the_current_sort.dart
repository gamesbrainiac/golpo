import 'package:flutter_test/flutter_test.dart';

/// Usage: the screen reader announces the current sort {'title'}
///
/// A node is labelled "Sort: Title" (the current sort) (the semantics handle opened by the
/// focus step is still held).
Future<void> theScreenReaderAnnouncesTheCurrentSort(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.bySemanticsLabel(RegExp('^Sort: $param1\$', caseSensitive: false)),
    findsOneWidget,
  );
}
