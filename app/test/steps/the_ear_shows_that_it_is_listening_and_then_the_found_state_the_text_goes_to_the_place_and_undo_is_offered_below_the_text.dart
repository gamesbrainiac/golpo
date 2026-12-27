import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the ear shows that it is listening and then the found state, the text goes to the place and Undo is offered below the text
Future<void>
theEarShowsThatItIsListeningAndThenTheFoundStateTheTextGoesToThePlaceAndUndoIsOfferedBelowTheText(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.ears.skipWhile((s) => s != EarState.working), [
    EarState.working,
    EarState.found,
  ]);
  expect(tab.seen, isEmpty, reason: 'the ear says it');
  // The marker is in view, in the paragraph the narrator reads.
  expect(tab.follow.markerBlock(tester), tab.follow.global(1, narratedBlock));
  expect(
    tester.getRect(find.byKey(placeUndoKey)).top,
    greaterThanOrEqualTo(tester.getRect(find.byType(CustomScrollView)).bottom),
  );
}
