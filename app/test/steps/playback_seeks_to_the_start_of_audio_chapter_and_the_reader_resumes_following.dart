import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: playback seeks to the start of audio chapter {10} and the reader resumes following
Future<void> playbackSeeksToTheStartOfAudioChapterAndTheReaderResumesFollowing(
  WidgetTester tester,
  num param1,
) async {
  final f = followScenario;
  expect(f.engine.chapterSeeks, [param1.toInt() - 1]);
  expect(followIndicatorText(tester), 'Following the audio chapter, on');
  expect(f.title(tester), 'Title ${param1.toInt() - 1}');
}
