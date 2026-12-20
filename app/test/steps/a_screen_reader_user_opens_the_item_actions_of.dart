import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader user opens the item actions of {'Dune'}
///
/// Turns the semantics tree on and opens the row's actions menu, the entry
/// point a screen reader user reaches next to the row.
Future<void> aScreenReaderUserOpensTheItemActionsOf(
  WidgetTester tester,
  String param1,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureGolpoApp(tester);
  await tester.tap(find.byTooltip('Actions for $param1'));
  await tester.pumpAndSettle();
}
