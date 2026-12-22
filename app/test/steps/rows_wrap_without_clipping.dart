import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';

/// Usage: rows wrap without clipping
///
/// No overflow was reported, and every control of the row is on screen at
/// the 44 point minimum (the controls wrap onto further lines).
Future<void> rowsWrapWithoutClipping(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await expectControlsReachable(
    tester,
    downloadsScenario.controller.current.first.id,
  );
}
