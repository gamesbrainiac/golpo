import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio advances ten minutes within chapter {3}
Future<void> theAudioAdvancesTenMinutesWithinChapter(
  WidgetTester tester,
  num param1,
) async {
  final f = followScenario;
  expect(f.audioChapter, param1.toInt() - 1);
  await f.advance(tester, const Duration(minutes: 10));
}
