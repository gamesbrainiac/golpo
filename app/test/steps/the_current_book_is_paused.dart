import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';
import '../support/player_harness.dart';

/// Usage: the current book is paused
///
/// The book engine and its backend are paused (and stayed so: nothing
/// resumes the book after a sample).
Future<void> theCurrentBookIsPaused(WidgetTester tester) async {
  expect(testPlayer.backend.status.playing, isFalse);
  expect(bookDetailEngine(tester).state.isPlaying, isFalse);
}
