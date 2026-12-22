import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_book_source.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} with file {1} of {12} complete
///
/// An active audiobook download of [param3] files whose first [param2] files
/// are complete; the player's book source has those files available.
Future<void> theDownloadsTabShowsWithFileOfComplete(
  WidgetTester tester,
  String param1,
  num param2,
  num param3,
) async {
  final s = downloadsScenario;
  final complete = param2.toInt();
  final count = param3.toInt();
  final item = s.item(
    param1,
    percent: 100 * complete ~/ count,
    firstFileComplete: complete >= 1,
  );
  s.titleOnScreen = param1;
  s.bookSource = FakeBookSource()
    ..add(
      PlayableBook(
        id: item.entry.bookId,
        title: param1,
        files: [
          for (var i = 0; i < count; i++)
            PlayableFile(
              index: i,
              location: '/downloads/${item.entry.id}/staged/$i.mp3',
              duration: const Duration(minutes: 10),
            ),
        ],
      ),
      available: {for (var i = 0; i < complete; i++) i},
    );
  s.controller.set([item]);
}
