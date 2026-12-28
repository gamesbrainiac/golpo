import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio is read through that paragraph
Future<void> theAudioIsReadThroughThatParagraph(WidgetTester tester) async {
  final f = followScenario;
  f.markedLengths.clear();
  while (f.positionMs < 37 * 60 * 1000) {
    await f.tick(tester, 1, stepMs: 4000);
    f.markedLengths.add(f.markerFraction(tester) ?? -1);
  }
}
