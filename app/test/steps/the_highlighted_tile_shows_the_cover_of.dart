import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';

import '../support/highlighted_harness.dart';

/// Usage: the highlighted tile shows the cover of {'Dune'}
///
/// The book has no cover file, so the tile draws the title's initials.
Future<void> theHighlightedTileShowsTheCoverOf(
  WidgetTester tester,
  String param1,
) async {
  expect(
    inHighlightedTile(
      find.byWidgetPredicate((w) => w is BookCover && w.title == param1),
    ),
    findsOneWidget,
  );
}
