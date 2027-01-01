import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/shell_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: a screen reader focuses the card of {'Dracula'}
///
/// Turns the semantics tree on, opens the app and reads the card's label; the
/// handle is released by the step that checks the symbol.
Future<void> aScreenReaderFocusesTheCardOf(
  WidgetTester tester,
  String param1,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureLibraryWithFakeLauncher(tester);
  expect(bookRowFinder(param1), findsOneWidget);
  focusedCardLabel = cardLabel(tester, param1);
  focusedCardTitle = param1;
}
