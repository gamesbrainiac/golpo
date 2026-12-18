import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_checks.dart';

/// Usage: the user selects the filter {'Not started'}
///
/// Opens the library, then the filter menu, and taps the named entry.
Future<void> theUserSelectsTheFilter(WidgetTester tester, String param1) async {
  await ensureLibraryWithFakeLauncher(tester);
  await tester.tap(find.byKey(libraryFilterButtonKey));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, param1));
  await tester.pumpAndSettle();
}
