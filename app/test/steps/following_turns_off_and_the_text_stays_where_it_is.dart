import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: following turns off and the text stays where it is
Future<void> followingTurnsOffAndTheTextStaysWhereItIs(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(followIndicatorText(tester), 'Estimated position  Off');
  expect(f.controller.location, f.marked);
}
