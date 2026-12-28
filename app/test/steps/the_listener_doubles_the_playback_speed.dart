import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the listener doubles the playback speed
///
/// Notes where the estimated place (a fraction of its paragraph) is at the
/// start, after five seconds and after five more seconds at twice the speed.
Future<void> theListenerDoublesThePlaybackSpeed(WidgetTester tester) async {
  final f = followScenario;
  double place() => f.controller.markerListenable.value!.fraction;
  final start = place();
  await f.play(tester, const Duration(seconds: 5));
  final once = place();
  f.setSpeed(2);
  await f.play(tester, const Duration(seconds: 5));
  f.markedLengths
    ..clear()
    ..addAll([start, once, place()]);
}
