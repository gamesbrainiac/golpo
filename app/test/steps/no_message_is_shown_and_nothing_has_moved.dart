import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no message is shown and nothing has moved
Future<void> noMessageIsShownAndNothingHasMoved(WidgetTester tester) async {
  final tab = listeningTab;
  expect(tab.seen, isEmpty);
  expect(tab.follow.rig.said, isEmpty);
  tab.expectNothingMoved(tester);
}
