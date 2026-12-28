import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the ear shows that it is listening and then the found state, the text goes to the place and no Undo is offered
Future<void>
theEarShowsThatItIsListeningAndThenTheFoundStateTheTextGoesToThePlaceAndNoUndoIsOffered(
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
  expect(find.textContaining('Undo'), findsNothing);
  expect(find.byKey(listeningBarKey), findsNothing, reason: 'all for the text');
}
