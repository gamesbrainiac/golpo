import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the listener doubles the playback speed
Future<void> theListenerDoublesThePlaybackSpeed(WidgetTester tester) async {
  final f = followScenario;
  final start = f.markerLength(tester);
  await f.play(tester, const Duration(seconds: 5));
  final once = f.markerLength(tester);
  f.setSpeed(2);
  await f.play(tester, const Duration(seconds: 5));
  f.markedLengths
    ..clear()
    ..addAll([start, once, f.markerLength(tester)]);
}
