import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader user moves focus across the navigation bar
///
/// Turns the semantics tree on, which is what a screen reader reads from. The
/// handle is released by the step that reads the tree.
Future<void> aScreenReaderUserMovesFocusAcrossTheNavigationBar(
  WidgetTester tester,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await tester.pump();
}
