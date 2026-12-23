import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: playback pauses or the sleep timer fires
///
/// The audio stops (either way the position stops moving) and a minute goes
/// by.
Future<void> playbackPausesOrTheSleepTimerFires(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 12);
  f.markedBlock = f.markerBlock(tester);
  f.marked = f.controller.location;
  f.setPlaying(false);
  await f.tick(tester, 60);
}
