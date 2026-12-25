import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/shell_harness.dart';

/// Usage: the screen reader announces {'selected'} for the row of {'Dune'}
///
/// The row's label ends with the state (the semantics handle opened by the
/// focus step is still held, and released here).
Future<void> theScreenReaderAnnouncesForTheRowOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final label = tester.getSemantics(bookRowFinder(param2)).label;
  expect(label, endsWith(', $param1'));
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}
