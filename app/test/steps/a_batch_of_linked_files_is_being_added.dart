import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/import_harness.dart';

/// Usage: a batch of {5} linked files is being added
///
/// Taps the add button, picks that many documents to link (nothing is
/// copied) and lets a scripted importer run them. Two files are done and the
/// third is being read for its details.
Future<void> aBatchOfLinkedFilesIsBeingAdded(
  WidgetTester tester,
  num count,
) async {
  final rig = importRig();
  final names = [for (var i = 1; i <= count; i++) 'chapter-$i.mp3'];
  final held = HeldImporter();
  rig.scripted = held;
  bddBatch = BddBatch(held, names);
  addTearDown(() => bddBatch = null);

  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await chooseFiles(tester);
  rig.picker.nextLinked = names;
  rig.picker.choose(const []);
  for (var i = 0; i < 100 && held.importCalls == 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(held.importCalls, 1);
  expect(held.lastLinked, hasLength(count.toInt()));
  expect(
    appContainer(tester).read(importFlowProvider).phase,
    ImportPhase.importing,
  );
  bddBatch!.advanceTo(2, stage: ImportStage.readingMetadata);
  await tester.pump(const Duration(milliseconds: 500));
}
