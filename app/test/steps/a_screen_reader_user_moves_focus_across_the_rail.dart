import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader user moves focus across the rail
///
/// Turns the semantics tree on, which is what a screen reader reads from. The
/// handle is released by the step that reads the tree.
Future<void> aScreenReaderUserMovesFocusAcrossTheRail(
  WidgetTester tester,
) async {
  expectRailShown(tester);
  screenReaderHandle = tester.ensureSemantics();
  await tester.pump();
}
