import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio plays on into the next paragraph
Future<void> theAudioPlaysOnIntoTheNextParagraph(WidgetTester tester) async {
  final f = followScenario;
  await f.play(tester, Duration(milliseconds: 6 * 60 * 1000 - f.positionMs));
  await f.play(tester, const Duration(seconds: 1));
}
