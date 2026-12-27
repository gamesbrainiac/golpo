import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the exported file holds every entry shown
Future<void> theExportedFileHoldsEveryEntryShown(WidgetTester tester) async {
  final (_, text) = scenarioLogExporter.saved.single;
  final lines = text.trimRight().split('\n');
  // The heading, then a line for each entry, oldest first.
  expect(lines, hasLength(scenarioLog.entries.length + 1));
  for (final (i, entry) in scenarioLog.entries.reversed.indexed) {
    expect(lines[i + 1], contains(entry.message));
    expect(lines[i + 1], contains(entry.fieldsJson ?? ''));
  }
}
