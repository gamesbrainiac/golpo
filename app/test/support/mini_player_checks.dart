// What the steps about the page under the mini player check
// (add-companion-texts task 2.35).
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/mini_player.dart';

/// How often a tile lay behind the mini player while the user scrolled.
int tilesUnderTheMiniPlayer = 0;

/// Whether a book's tile lies behind the mini player now.
bool tileBehindMiniPlayer(WidgetTester tester) {
  final mini = tester.getRect(find.byKey(miniPlayerKey));
  return find
      .byType(BookRow)
      .evaluate()
      .any((e) => tester.getRect(find.byWidget(e.widget)).overlaps(mini));
}
