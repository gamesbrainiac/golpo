import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/acquisition_clear_text.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:material_ui/material_ui.dart' show TextButton;

import '../support/acquisition_clear_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps {'Clear acquisition history'} on the acquisition history screen and confirms
///
/// Opens the history screen, taps the clear action and confirms the dialog.
Future<void> theUserTapsOnTheAcquisitionHistoryScreenAndConfirms(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, acquisitionClearAction);
  await pumpGolpoApp(
    tester,
    location: acquisitionHistoryLocation,
    overrides: acquisitionHistoryOverrides(),
  );
  await tester.tap(find.byKey(acquisitionClearKey));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(TextButton, acquisitionClearConfirm));
  await tester.pumpAndSettle();
  // The clear is asynchronous store work: let it land before the restart.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}
