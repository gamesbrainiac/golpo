import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

import '../support/import_harness.dart';

/// Usage: a {3} GB m4b file is being imported
///
/// Taps the add button, picks one m4b and lets a scripted importer report it
/// 70 percent through its [gigabytes] (a 3 GB copy is never really made; the
/// real pipeline's handling of that size is in
/// `packages/golpo_core/test/library/large_import_test.dart`). The progress
/// sheet shows the size, then is hidden so the rest of the app can be used
/// while the import keeps running.
Future<void> aGbM4bFileIsBeingImported(
  WidgetTester tester,
  num gigabytes,
) async {
  final rig = importRig();
  final held = HeldImporter();
  rig.scripted = held;
  final bytes = (gigabytes * 1024 * 1024 * 1024).round();

  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await chooseFiles(tester);
  rig.picker.choose([('untagged.mp3', 'story.m4b')]);
  for (var i = 0; i < 100 && held.importCalls == 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(held.importCalls, 1);
  held.advance(
    total: 1,
    completed: 0,
    name: 'story.m4b',
    inner: 0.7,
    fileBytes: bytes,
  );
  await tester.pump(const Duration(milliseconds: 500));
  final state = appContainer(tester).read(importFlowProvider);
  expect(state.importing, isTrue);
  expect(find.text('70% · 2.1 GB of 3.0 GB'), findsOneWidget);
  expect(tester.takeException(), isNull);

  await tester.tap(find.byKey(importSheetHideKey));
  await tester.pumpAndSettle();
  expect(find.byKey(importProgressKey), findsOneWidget);
}
