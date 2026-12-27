import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_log_harness.dart';

/// Usage: a screen reader reads them in that order
Future<void> aScreenReaderReadsThemInThatOrder(WidgetTester tester) async {
  // As wide as before, and so high that nothing waits to be scrolled to.
  tester.view.physicalSize = Size(tester.view.physicalSize.width, 6000);
  final handle = tester.ensureSemantics();
  await tester.pumpAndSettle();
  final fields = [
    for (final label in spokenLabels(tester))
      if (label.contains('\n')) label.split('\n').first,
  ];
  expect(fields.take(4), ['Address', 'Status', 'Duration', 'Cause']);
  handle.dispose();
}
