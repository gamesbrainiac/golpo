import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Dune'} shows a typographic cover with the initials {'D'} in the theme colours
Future<void> theRowOfShowsATypographicCoverWithTheInitialsInTheThemeColours(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final fallback = find.descendant(
    of: bookRowFinder(param1),
    matching: find.byKey(const ValueKey('book-cover-fallback')),
  );
  expect(fallback, findsOneWidget);
  final box = tester.widget<DecoratedBox>(fallback);
  expect(coverTints, contains((box.decoration as BoxDecoration).color));
  expect(
    find.descendant(of: fallback, matching: find.text(param2)),
    findsOneWidget,
  );
}
