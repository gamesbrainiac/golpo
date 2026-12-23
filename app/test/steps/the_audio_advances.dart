import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio advances
///
/// Three minutes of audio, played ten seconds of audio each second, so the
/// estimated paragraph leaves the comfortable zone at least once.
Future<void> theAudioAdvances(WidgetTester tester) async {
  final f = followScenario;
  f.marked = f.controller.location;
  f.markedBlock = f.markerBlock(tester);
  await f.advance(tester, const Duration(minutes: 3));
}
