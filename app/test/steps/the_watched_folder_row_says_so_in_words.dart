import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_overview_harness.dart';

/// Usage: the Watched folder row says so in words
Future<void> theWatchedFolderRowSaysSoInWords(WidgetTester tester) async {
  const words = 'Golpo can no longer open it';
  expect(settingsStateLine(tester, SettingsSection.watchedFolder), words);
  final line = tester.widget<Text>(find.text(words));
  final theme = Theme.of(tester.element(find.text(words)));
  expect(line.style?.color, theme.colorScheme.error);
}
