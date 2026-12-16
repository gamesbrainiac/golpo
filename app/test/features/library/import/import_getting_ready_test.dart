import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/import_harness.dart';
import '../../../support/shell_harness.dart';

const _uri = 'content://docs/a.mp3';

/// A running app whose pick is linked, with the grant check held open by
/// [ImportTestRig.picker]'s `holdGrants` and the first read held by
/// [HeldImporter].
Future<
  ({ImportTestRig rig, HeldImporter importer, FakeDocumentAccess documents})
>
_start(WidgetTester tester) async {
  final rig = ImportTestRig();
  rig.picker
    ..nextLinked = ['a.mp3']
    ..holdGrants = Completer<void>();
  final importer = HeldImporter();
  final documents = rig.documents
    ..addDocument(_uri, displayName: 'a.mp3')
    ..seedGrant(_uri);
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: [...rig.overrides, importer.asOverride],
  );
  return (rig: rig, importer: importer, documents: documents);
}

void main() {
  testWidgets('the sheet is on screen while the grant check is pending, and '
      'stays until the first file starts', (tester) async {
    final said = captureAnnouncements(tester);
    final run = await _start(tester);

    await tester.tap(find.byKey(importAddButtonKey));
    await tester.pump();
    // One frame later the sheet is there: the picker has closed, the grant
    // check is still pending and nothing was handed to the importer.
    await tester.pump(const Duration(milliseconds: 100));
    expect(run.rig.picker.pickedCalls, 1);
    expect(run.importer.importCalls, 0);
    expect(find.byKey(importSheetKey), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(importSheetFileKey)).data,
      'Getting ready…',
    );
    expect(said, ['Getting ready to import']);

    // The grants are checked; the first read is still pending.
    run.rig.picker.holdGrants!.complete();
    for (var i = 0; i < 100 && run.importer.importCalls == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(run.importer.importCalls, 1);
    expect(find.byKey(importSheetKey), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(importSheetFileKey)).data,
      'Getting ready…',
    );
    expect(appContainer(tester).read(importFlowProvider).gettingReady, isTrue);

    // The first file starts: the stage lines take over.
    run.importer.advance(
      total: 1,
      completed: 0,
      name: 'a.mp3',
      stage: ImportStage.validating,
    );
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(importSheetFileKey)).data, 'a.mp3');
    expect(appContainer(tester).read(importFlowProvider).gettingReady, isFalse);
    expect(said, ['Getting ready to import', 'Importing 1 file']);
    run.importer.finish(ImportSummary());
    await tester.pumpAndSettle();
  });

  testWidgets('a picker that returns nothing shows no sheet', (tester) async {
    final rig = ImportTestRig();
    final importer = HeldImporter();
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: [...rig.overrides, importer.asOverride],
    );
    await tester.tap(find.byKey(importAddButtonKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(importSheetKey), findsNothing);
    expect(
      appContainer(tester).read(importFlowProvider).phase,
      ImportPhase.idle,
    );
  });

  testWidgets('Cancel while getting ready imports nothing and releases the '
      'grants the pick took', (tester) async {
    final run = await _start(tester);
    await tester.tap(find.byKey(importAddButtonKey));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(importSheetKey), findsOneWidget);
    expect((await run.documents.persistedGrants()).map((g) => g.uri), [_uri]);

    await tester.tap(find.byKey(importSheetCancelKey));
    await tester.pump();
    expect(appContainer(tester).read(importFlowProvider).cancelling, isTrue);

    // The grant check finishes; the pick is dropped and its grant given back.
    run.rig.picker.holdGrants!.complete();
    for (var i = 0; i < 100; i++) {
      if (!appContainer(tester).read(importFlowProvider).busy) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(run.importer.importCalls, 0);
    expect(appContainer(tester).read(importFlowProvider).busy, isFalse);
    expect(find.byKey(importSheetKey), findsNothing);
    expect(await run.documents.persistedGrants(), isEmpty);
  });
}
