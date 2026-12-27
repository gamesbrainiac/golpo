import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: the account of {'Mock Store'} changes to one with {9} credits
///
/// While the confirmation is open: what a sign-in on the Plugins tab does.
Future<void> theAccountOfChangesToOneWithCredits(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  recordAnnouncements(tester);
  bookScenario.account = AcquisitionAccount.signedIn(balance: param2.toInt());
  bookScenario.ports.generations.raise(
    pluginScenario.plugin(param1).id,
    PluginGenerationCause.account,
  );
  await tester.pumpAndSettle();
}
