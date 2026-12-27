import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no message is shown, the ear is as it was and nothing has moved
Future<void> noMessageIsShownTheEarIsAsItWasAndNothingHasMoved(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.seen, isEmpty);
  expect(tab.ears, [EarState.none]);
  expect(tab.follow.rig.said, isEmpty);
  tab.expectNothingMoved(tester);
}
