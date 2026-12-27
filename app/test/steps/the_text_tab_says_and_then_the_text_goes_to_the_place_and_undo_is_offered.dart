import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the Text tab says {'Listening...'} and then {'Place found'}, the text goes to the place and Undo is offered
Future<void> theTextTabSaysAndThenTheTextGoesToThePlaceAndUndoIsOffered(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final tab = listeningTab;
  expect(tab.seen, [param1, param2]);
  // The marker is in view, in the paragraph the narrator reads.
  expect(tab.follow.markerBlock(tester), tab.follow.global(1, narratedBlock));
  expect(find.byKey(placeUndoKey), findsOneWidget);
}
