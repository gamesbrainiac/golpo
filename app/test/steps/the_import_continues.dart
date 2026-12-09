import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';

import '../support/import_harness.dart';

/// Usage: the import continues
///
/// The flow is still importing, and the pipeline still takes progress.
Future<void> theImportContinues(WidgetTester tester) async {
  final state = appContainer(tester).read(importFlowProvider);
  expect(state.importing, isTrue);
  final batch = bddBatch!;
  final before = state.completed;
  batch.advanceTo(before + 1);
  await tester.pump(const Duration(milliseconds: 500));
  expect(appContainer(tester).read(importFlowProvider).completed, before + 1);
  expect(find.textContaining('${before + 1} of ${batch.total}'), findsWidgets);
}
