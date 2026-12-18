import 'package:flutter_test/flutter_test.dart';

import '../support/spend_sheet_harness.dart';

/// Usage: a screen reader focuses the confirmation sheet
///
/// Opens the sheet (the screen reader is on already) and waits until its
/// confirm button is armed.
Future<void> aScreenReaderFocusesTheConfirmationSheet(WidgetTester tester) =>
    openSpendSheet(tester);
