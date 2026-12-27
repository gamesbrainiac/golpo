import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/listening_tab_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the result is announced once and the focus stays on the button
Future<void> theResultIsAnnouncedOnceAndTheFocusStaysOnTheButton(
  WidgetTester tester,
) async {
  final said = listeningTab.follow.rig.said;
  expect(said.where((s) => s == placeFoundLabel), hasLength(1));
  final button = find.byKey(findMyPlaceKey);
  // The button is still the same node, enabled, with its name.
  expect(
    tester.getSemantics(button),
    isSemantics(label: findMyPlaceLabel, isButton: true, isEnabled: true),
  );
  expect(FocusManager.instance.primaryFocus?.debugLabel, findMyPlaceLabel);
  releaseScreenReader();
}
