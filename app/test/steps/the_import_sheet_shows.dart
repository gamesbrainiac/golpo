import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';

import '../support/import_harness.dart';

/// Usage: the import sheet shows {'Getting ready'}
///
/// The sheet is on screen with that text while the grant check is still
/// pending and no file was handed to the importer.
Future<void> theImportSheetShows(WidgetTester tester, String text) async {
  final rig = importRig();
  expect(rig.picker.holdGrants?.isCompleted, isFalse);
  expect(bddBatch!.importer.importCalls, 0);
  expect(find.byKey(importSheetKey), findsOneWidget);
  expect(find.byKey(importSheetFileKey), findsOneWidget);
  expect(find.textContaining(text), findsAtLeastNWidgets(1));
}
