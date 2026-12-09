import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';

import '../support/import_harness.dart';

/// Usage: the {2} finished files are not imported again
///
/// Still the one import that started (no second run began on return), over
/// the whole batch, and the finished count never went back.
Future<void> theFinishedFilesAreNotImportedAgain(
  WidgetTester tester,
  num finished,
) async {
  final batch = bddBatch!;
  expect(batch.importer.importCalls, 1);
  expect(batch.importer.lastPaths, hasLength(batch.total));
  expect(
    appContainer(tester).read(importFlowProvider).completed,
    greaterThanOrEqualTo(finished.toInt()),
  );
}
