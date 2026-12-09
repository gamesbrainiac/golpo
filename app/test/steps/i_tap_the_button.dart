import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: I tap the {'Add books'} button
///
/// Finds the button by its tooltip (the add button) or its text.
Future<void> iTapTheButton(WidgetTester tester, String label) async {
  await ensureGolpoApp(tester);
  final byTooltip = find.byTooltip(label);
  await tester.tap(
    byTooltip.evaluate().isNotEmpty ? byTooltip : find.text(label),
  );
  await tester.pumpAndSettle();
}
