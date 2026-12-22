import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/theme/golpo_palette.dart';

import '../support/player_text_harness.dart';

/// Usage: the reader background and text colours switch
Future<void> theReaderBackgroundAndTextColoursSwitch(
  WidgetTester tester,
) async {
  final before = playerTextScenario.stylesBefore!;
  final now = readerStylesNow(tester);
  expect(now.background, isNot(before.background));
  expect(now.body.color, isNot(before.body.color));
  expect(now.background, GolpoPalette.light.ground);
}
