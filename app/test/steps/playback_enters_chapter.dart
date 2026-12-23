import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: playback enters chapter {4}
Future<void> playbackEntersChapter(WidgetTester tester, num param1) async {
  followScenario.audio(param1.toInt() - 1);
  await followScenario.settle(tester);
}
