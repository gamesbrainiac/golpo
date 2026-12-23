import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: playback is on a Cast speaker
///
/// Only the playback position feeds the estimate, so a remote output is the
/// same scripted position as the phone speaker's; the reader opens at the
/// audio of text chapter 2 and the position is noted.
Future<void> playbackIsOnACastSpeaker(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 3);
  f.marked = f.controller.location;
}
