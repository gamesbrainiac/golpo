import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/acquisition_clear_harness.dart';

/// Usage: the acquisition history keeps a completed purchase of {'Dracula'}
///
/// Adds one completed record of [param1] to the history store.
Future<void> theAcquisitionHistoryKeepsACompletedPurchaseOf(
  WidgetTester tester,
  String param1,
) async {
  await tester.runAsync(
    () => addAcquisitionRecord(
      pluginName: 'Mock Store',
      title: param1,
      outcome: AcquisitionOutcome.completed,
    ),
  );
}
