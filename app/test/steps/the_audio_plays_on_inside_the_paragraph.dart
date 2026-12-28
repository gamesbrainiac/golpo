import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio plays on inside the paragraph
Future<void> theAudioPlaysOnInsideTheParagraph(WidgetTester tester) async {
  final f = followScenario;
  f.markedLengths
    ..clear()
    ..add(f.markerLength(tester));
  for (var i = 0; i < 10; i++) {
    await f.play(tester, const Duration(milliseconds: 500));
    f.markedLengths.add(f.markerLength(tester));
  }
}
