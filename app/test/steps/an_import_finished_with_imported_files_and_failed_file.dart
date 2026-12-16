import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: an import finished with {2} imported files and {1} failed file
///
/// A screen reader is on. Files are picked and a scripted importer ends the
/// batch with that many books and rejected files; the summary dialog opens
/// on its own (the next step waits for it).
Future<void> anImportFinishedWithImportedFilesAndFailedFile(
  WidgetTester tester,
  num imported,
  num failed,
) async {
  screenReaderHandle = tester.ensureSemantics();
  releaseHandleAfterAnnounce = true;
  addTearDown(() => releaseHandleAfterAnnounce = false);
  final rig = importRig();
  final held = HeldImporter();
  rig.scripted = held;
  final good = imported.toInt();
  final names = [
    for (var i = 0; i < good + failed.toInt(); i++)
      i < good ? 'good-${i + 1}.mp3' : 'broken-${i - good + 1}.mp3',
  ];
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await chooseFiles(tester);
  rig.picker.choose([for (final n in names) ('untagged.mp3', n)]);
  for (var i = 0; i < 100 && held.importCalls == 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(held.importCalls, 1);
  held.finish(
    ImportSummary(
      imported: [
        for (var i = 0; i < good; i++)
          ImportedBookEntry(
            bookId: 'book-$i',
            title: names[i],
            requestIndex: i,
          ),
      ],
      rejected: [
        for (var i = good; i < names.length; i++)
          RejectedFile(
            fileName: names[i],
            reason: RejectionReason.unreadableAudio,
            requestIndex: i,
          ),
      ],
    ),
  );
  await tester.pump();
  await tester.pump();
  expect(appContainer(tester).read(importFlowProvider).phase, ImportPhase.idle);
}
