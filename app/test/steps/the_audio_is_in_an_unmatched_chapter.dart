import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the audio is in an unmatched chapter
///
/// Audio chapter 2 has no text chapter; the reader stays where it is.
Future<void> theAudioIsInAnUnmatchedChapter(WidgetTester tester) async {
  final f = await openAutoScroll(tester, matches: [0, null, 2, 3, 4, 5]);
  f.marked = f.controller.location;
  await f.advance(tester, const Duration(minutes: 3));
}
