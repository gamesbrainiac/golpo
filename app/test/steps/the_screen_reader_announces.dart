import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the screen reader announces {'Add books'}
///
/// A node with exactly that label is in the semantics tree (the semantics
/// handle opened by the focus step is still held).
Future<void> theScreenReaderAnnounces(WidgetTester tester, String text) async {
  expect(find.bySemanticsLabel(text), findsOneWidget);
  if (releaseHandleAfterAnnounce) {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
    releaseHandleAfterAnnounce = false;
  }
}
