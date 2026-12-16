import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

import '../support/import_harness.dart';

/// Usage: a batch of {5} files is importing
///
/// Taps the add button, picks that many files and lets a scripted importer
/// run them. Two files are done and the third is being copied, so the
/// progress is 40 percent. [bddBatch] drives the later steps.
Future<void> aBatchOfFilesIsImporting(WidgetTester tester, num count) async {
  final rig = importRig();
  final names = [for (var i = 1; i <= count; i++) 'chapter-$i.mp3'];
  final held = HeldImporter();
  rig.scripted = held;
  bddBatch = BddBatch(held, names);
  addTearDown(() => bddBatch = null);

  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await chooseFiles(tester);
  rig.picker.choose([for (final n in names) ('untagged.mp3', n)]);
  // The importer is prepared on real futures; give them time.
  for (var i = 0; i < 100 && held.importCalls == 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(held.importCalls, 1);
  expect(
    appContainer(tester).read(importFlowProvider).phase,
    ImportPhase.importing,
  );
  bddBatch!.advanceTo(2);
  await tester.pump(const Duration(milliseconds: 500));
}
