import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: each control has a label naming action and title, for example {'Pause Dracula'}
///
/// Every control is a button whose label ends with the title; one of them
/// reads exactly the example.
Future<void> eachControlHasALabelNamingActionAndTitleForExample(
  WidgetTester tester,
  String param1,
) async {
  final nodes = downloadsScenario.controlNodes;
  expect(nodes, isNotEmpty);
  final title = param1.split(' ').last;
  for (final n in nodes) {
    final data = n.getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue, reason: data.label);
    expect(data.label, endsWith(' $title'));
    expect(data.label.length, greaterThan(title.length + 1));
  }
  expect([for (final n in nodes) n.getSemanticsData().label], contains(param1));
}
