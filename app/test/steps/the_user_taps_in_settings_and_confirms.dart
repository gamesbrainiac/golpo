import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/search_history_section.dart';
import 'package:golpo/features/settings/search_history_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

/// Usage: the user taps "Clear search history" in Settings and confirms
Future<void> theUserTapsInSettingsAndConfirms(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, searchHistoryClearAction);
  await pumpGolpoApp(tester, location: AppRoutes.settings);
  // The list builds its sections lazily and this one is below the fold.
  await tester.scrollUntilVisible(
    find.byKey(searchHistoryClearKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.byKey(searchHistoryClearKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(searchHistoryClearKey));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(TextButton, searchHistoryConfirm));
  await tester.pumpAndSettle();
  // The clear is real (asynchronous) store work: let it land before the app
  // is restarted or checked.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pump();
}
