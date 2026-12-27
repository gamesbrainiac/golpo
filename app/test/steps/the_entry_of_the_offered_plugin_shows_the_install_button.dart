import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the entry of the offered plugin {'LibriVox'} shows the Install button
Future<void> theEntryOfTheOfferedPluginShowsTheInstallButton(
  WidgetTester tester,
  String param1,
) async {
  expect(offeredInstallButton(param1), findsOneWidget);
}
