import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the entry of the offered plugin {'LibriVox'} reads its name, its sentence and {'Not installed'}
Future<void> theEntryOfTheOfferedPluginReadsItsNameItsSentenceAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final id = pluginScenario.offeredId(param1);
  final node = tester.getSemantics(find.byKey(offeredInfoKey(id)));
  expect(
    node.label,
    '$param1\n${pluginScenario.offered[id]!.sentence}\n$param2',
  );
}
