import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';

import '../support/replace_unlink_harness.dart';

/// Usage: the player shows the Text tab of {'Dracula'}
///
/// A book with a link whose remembered tab is Text, on the seam task 2.15's
/// player reads ([effectivePlayerTabProvider]).
Future<void> thePlayerShowsTheTextTabOf(
  WidgetTester tester,
  String param1,
) async {
  final rig = playerTabRig();
  await settleTabs(tester);
  // Not awaited: its futures complete on the pumps below.
  unawaited(rig.selectText());
  await settleTabs(tester);
  expect(rig.tab, PlayerTab.text);
}
