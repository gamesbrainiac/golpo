import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/player_ui_harness.dart';
import '../support/settings_section.dart';

/// Usage: it says the name and the state as one button, and nothing about the icon
Future<void> itSaysTheNameAndTheStateAsOneButtonAndNothingAboutTheIcon(
  WidgetTester tester,
) async {
  final node = tester.getSemantics(settingsRow(SettingsSection.downloads));
  final data = node.getSemanticsData();
  expect(data.label, 'Downloads, Over Wi-Fi only');
  expect(data.flagsCollection.isButton, isTrue);
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  expect(node.childrenCount, 0);
  // The name of its group is a heading.
  final group = tester.getSemantics(find.text('Getting books'));
  expect(group.label, 'Getting books');
  expect(group.flagsCollection.isHeader, isTrue);
  releaseScreenReader();
}
