import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: {2} of the {5} files have finished importing
///
/// The scripted batch reports that many files done.
Future<void> ofTheFilesHaveFinishedImporting(
  WidgetTester tester,
  num done,
  num total,
) async {
  final batch = bddBatch!;
  expect(batch.total, total);
  batch.advanceTo(done.toInt());
  await tester.pump(const Duration(milliseconds: 500));
}
