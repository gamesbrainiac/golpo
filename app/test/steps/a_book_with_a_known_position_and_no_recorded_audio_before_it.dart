import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/recap_harness.dart';

/// Usage: a book with a known position and no recorded audio before it
Future<void> aBookWithAKnownPositionAndNoRecordedAudioBeforeIt(
  WidgetTester tester,
) async {
  final world = await openRecapPlayer(tester, heard: 0);
  await testLibrary.progress.setPosition(
    world.bookId,
    (3.5 * recapChapterMs).round(),
  );
  await testLibrary.progress.flush();
}
