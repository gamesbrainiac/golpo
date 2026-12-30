import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';

import '../support/plugin_ui_harness.dart';
import 'an_installed_plugin_that_declares_only.dart';

/// Usage: the user turns on {'Allow any website'} on its page
Future<void> theUserTurnsOnOnItsPage(WidgetTester tester, String param1) async {
  await openPluginScreen(tester, detailLocationOf(listingPlugin));
  final row = find.byType(PluginAnyWebsiteRow);
  await showInPluginDetail(tester, row);
  expect(find.descendant(of: row, matching: find.text(param1)), findsOneWidget);
  await tester.tap(find.byKey(accessAllowAnyWebsiteKey));
  await tester.pump();
  // The confirming button answers only after a moment.
  await tester.pump(anyWebsiteArmDelay);
  await tester.pumpAndSettle();
}
