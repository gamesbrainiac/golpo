import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the user increases the font size {2} steps
Future<void> theUserIncreasesTheFontSizeSteps(
  WidgetTester tester,
  num param1,
) async {
  final rig = readerScenario.open;
  rig.appearance.value = rig.appearance.value.copyWith(
    fontStep: rig.appearance.value.fontStep + param1.toInt(),
  );
  await rig.settle(tester);
}
