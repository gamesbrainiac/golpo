import 'package:flutter_test/flutter_test.dart';

import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the text goes to the place, and no button and no Undo is offered
Future<void> theTextGoesToThePlaceAndNoButtonAndNoUndoIsOffered(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  // The marker is in view, in the paragraph the narrator reads.
  expect(tab.follow.markerBlock(tester), tab.follow.global(1, narratedBlock));
  expect(tab.seen, isEmpty);
  expect(tab.positionButton, [false]);
  expect(find.textContaining('Undo'), findsNothing);
  expect(find.byKey(listeningBarKey), findsNothing, reason: 'all for the text');
}
