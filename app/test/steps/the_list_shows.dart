import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

/// Usage: the list shows {'Revisit'}
Future<void> theListShows(WidgetTester tester, String param1) async {
  expect(
    find.descendant(
      of: find.byKey(bookmarkListKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
  expect(find.text('Great quote'), findsNothing);
}
