import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the listener pauses in the middle of the paragraph
Future<void> theListenerPausesInTheMiddleOfTheParagraph(
  WidgetTester tester,
) async {
  final f = followScenario..setPlaying(false);
  await tester.pump();
  f.markedLengths
    ..clear()
    ..add(f.markerLength(tester));
}
