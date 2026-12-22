import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/reader_harness.dart';

/// Usage: the user picks the largest font size and widest margins
Future<void> theUserPicksTheLargestFontSizeAndWidestMargins(
  WidgetTester tester,
) async {
  final rig = readerScenario.open;
  rig.appearance.value = rig.appearance.value.copyWith(
    fontStep: ReaderAppearance.maxFontStep,
    margin: ReaderMargin.wide,
  );
  await rig.settle(tester);
}
