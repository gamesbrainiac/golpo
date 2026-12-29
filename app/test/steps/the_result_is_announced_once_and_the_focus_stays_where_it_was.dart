import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/listening_tab_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the result is announced once and the focus stays where it was
Future<void> theResultIsAnnouncedOnceAndTheFocusStaysWhereItWas(
  WidgetTester tester,
) async {
  final said = listeningTab.follow.rig.said;
  expect(said.where((s) => s == placeFoundLabel), hasLength(1));
  expect(listeningTab.contentsHasFocus(tester), isTrue);
  releaseScreenReader();
}
