import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Dune'} shows the cover
Future<void> theRowOfShowsTheCover(WidgetTester tester, String param1) async {
  expect(
    find.descendant(
      of: bookRowFinder(param1),
      matching: find.byType(BookCover),
    ),
    findsOneWidget,
  );
}
