import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

/// Usage: the continue-listening card shows the cover of {'Dune'}
///
/// The book has no cover file, so the card draws the title's initials.
Future<void> theContinuelisteningCardShowsTheCoverOf(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: find.byKey(continueCardKey),
      matching: find.byWidgetPredicate(
        (w) => w is BookCover && w.title == param1,
      ),
    ),
    findsOneWidget,
  );
}
