import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/mini_player_checks.dart';

/// Usage: tiles went on under the mini player and the last one ends above it
Future<void> tilesWentOnUnderTheMiniPlayerAndTheLastOneEndsAboveIt(
  WidgetTester tester,
) async {
  expect(tilesUnderTheMiniPlayer, greaterThan(0));
  final last = find.byWidgetPredicate(
    (w) => w is BookRow && w.title == 'Book 30',
  );
  expect(
    tester.getRect(last).bottom,
    lessThanOrEqualTo(tester.getRect(find.byKey(miniPlayerKey)).top),
  );
}
