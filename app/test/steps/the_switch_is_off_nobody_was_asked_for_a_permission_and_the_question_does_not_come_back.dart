import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is off, nobody was asked for a permission, and the question does not come back
Future<void>
theSwitchIsOffNobodyWasAskedForAPermissionAndTheQuestionDoesNotComeBack(
  WidgetTester tester,
) async {
  expect(listeningTab.recogniser.prepared, isEmpty);
  await expectOffAndNeverAskedAgain(tester);
}
