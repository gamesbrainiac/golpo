import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the progress indicator
///
/// Turns the semantics tree on and checks the progress bar is in it; the
/// handle is released by the step that checks a button's size.
Future<void> aScreenReaderFocusesTheProgressIndicator(
  WidgetTester tester,
) async {
  screenReaderHandle = tester.ensureSemantics();
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.byKey(importSheetBarKey), findsOneWidget);
}
