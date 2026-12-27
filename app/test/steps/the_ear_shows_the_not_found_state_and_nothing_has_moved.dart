import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the ear shows the not found state and nothing has moved
Future<void> theEarShowsTheNotFoundStateAndNothingHasMoved(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.ears.last, EarState.notFound);
  tab.expectNothingMoved(tester);
}
