import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';

import '../support/replace_unlink_harness.dart';

/// Usage: the player shows the Cover view
Future<void> thePlayerShowsTheCoverView(WidgetTester tester) async {
  expect(playerTabRig().tab, PlayerTab.cover);
}
