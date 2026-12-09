import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the {'Add books'} button
///
/// Turns the semantics tree on, which is what a screen reader reads from;
/// the handle is released by the step that checks the button's size.
Future<void> aScreenReaderFocusesTheButton(
  WidgetTester tester,
  String label,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
  expect(find.bySemanticsLabel(label), findsOneWidget);
}
