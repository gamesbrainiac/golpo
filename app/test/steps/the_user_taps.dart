import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';

import '../support/companion_card_harness.dart';
import '../support/follow_harness.dart';
import '../support/read_card_harness.dart';
import '../support/search_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps {'Sign in to search Mock Store'}
///
/// Taps the first control showing that text. In a Companion text card
/// scenario that has seeded its book but not opened the screen yet, the screen
/// opens first (the Read scenarios). In a follow scenario the two reader
/// controls are found by key ("Estimated position" is a rich label).
Future<void> theUserTaps(WidgetTester tester, String param1) async {
  final follow = followScenarioOrNull;
  if (follow != null) {
    follow.marked = follow.controller.location;
    final key = switch (param1) {
      'Estimated position' => followIndicatorKey,
      'Listen from this chapter' => listenFromChapterKey,
      _ => null,
    };
    if (key != null) {
      await tester.tap(find.byKey(key));
      await follow.settle(tester);
      return;
    }
  }
  if (!golpoAppPumped && cardScenario.book != null) {
    await ensureReadScreen(tester);
  }
  final target = find.text(param1).first;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settleSearch(tester);
}
