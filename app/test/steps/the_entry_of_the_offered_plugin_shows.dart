import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the entry of the offered plugin {'LibriVox'} shows {'Installed'}
Future<void> theEntryOfTheOfferedPluginShows(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(
    find.descendant(
      of: find.byKey(offeredEntryKey(pluginScenario.offeredId(param1))),
      matching: find.text(param2),
    ),
    findsOneWidget,
  );
  expect(offeredInstallButton(param1), findsNothing);
}
