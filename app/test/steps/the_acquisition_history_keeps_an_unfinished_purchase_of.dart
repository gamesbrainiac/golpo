import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/acquisition_clear_harness.dart';

/// Usage: the acquisition history keeps an unfinished purchase of {'Emma'}
///
/// Adds one pending record of [param1] to the history store: an unfinished
/// purchase, which a clear must keep.
Future<void> theAcquisitionHistoryKeepsAnUnfinishedPurchaseOf(
  WidgetTester tester,
  String param1,
) async {
  await tester.runAsync(
    () => addAcquisitionRecord(
      pluginName: 'Mock Store',
      title: param1,
      outcome: AcquisitionOutcome.pending,
    ),
  );
}
