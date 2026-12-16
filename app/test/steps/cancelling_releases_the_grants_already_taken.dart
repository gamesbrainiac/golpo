import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';

import '../support/import_harness.dart';

/// Usage: cancelling releases the grants already taken
///
/// Cancel on the sheet while "Getting ready"; once the grant check ends,
/// nothing is imported, the flow is idle and the platform holds none of the
/// grants the pick took.
Future<void> cancellingReleasesTheGrantsAlreadyTaken(
  WidgetTester tester,
) async {
  final rig = importRig();
  // The sheet has finished sliding in.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.byKey(importSheetCancelKey));
  await tester.pump();
  rig.picker.holdGrants!.complete();
  final container = appContainer(tester);
  for (var i = 0; i < 100 && container.read(importFlowProvider).busy; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
  expect(container.read(importFlowProvider).busy, isFalse);
  expect(bddBatch!.importer.importCalls, 0);
  expect(await rig.documents.persistedGrants(), isEmpty);
}
