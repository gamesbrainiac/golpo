import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/watched_folder_section.dart';

import '../support/import_harness.dart';
import '../support/watched_folder_harness.dart';

/// Usage: I pick a folder with audio files in Settings with the system folder picker
Future<void> iPickAFolderWithAudioFilesInSettingsWithTheSystemFolderPicker(
  WidgetTester tester,
) async {
  seedWatchedTree();
  await pumpWatchedFolderSettings(tester);
  importRig().picker.nextFolder = watchedTree;
  // Up from the bottom bar, which can cover the row.
  final choose = find.byKey(watchedFolderChooseKey);
  await tester.scrollUntilVisible(
    choose,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(choose), alignment: 0.2);
  await tester.pumpAndSettle();
  await tester.tap(choose);
  await tester.pumpAndSettle();
}
