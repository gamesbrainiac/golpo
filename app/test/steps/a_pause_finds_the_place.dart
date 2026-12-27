import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a pause finds the place
Future<void> aPauseFindsThePlace(WidgetTester tester) async {
  await listeningTab.pause(tester);
  expect(listeningTab.ear(tester).value, placeFoundLabel);
}
