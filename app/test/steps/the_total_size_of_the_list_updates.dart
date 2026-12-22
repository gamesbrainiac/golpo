import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo_core/golpo_core.dart' show formatDownloadBytes;
import 'package:material_ui/material_ui.dart' show Text;

import '../support/unlinked_texts_harness.dart';

/// Usage: the total size of the list updates
Future<void> theTotalSizeOfTheListUpdates(WidgetTester tester) async {
  final remaining = unlinkedScenario.port.texts.fold<int>(
    0,
    (sum, t) => sum + t.sizeBytes,
  );
  expect(
    tester.widget<Text>(find.byKey(unlinkedTextsTotalKey)).data,
    'Total: ${formatDownloadBytes(remaining)}',
  );
}
