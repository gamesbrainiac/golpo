import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the row of {'Dune'}
///
/// Turns the semantics tree on, which is what a screen reader reads from;
/// the handle is released by the step that reads the row.
Future<void> aScreenReaderFocusesTheRowOf(
  WidgetTester tester,
  String param1,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
}
