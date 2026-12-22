import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';

/// Usage: the contents list shows a single entry {'Whole text'}
Future<void> theContentsListShowsASingleEntry(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(readerContentsListKey), findsOneWidget);
  expect(find.byKey(readerContentsRowKey(0)), findsOneWidget);
  expect(find.byKey(readerContentsRowKey(1)), findsNothing);
  expect(
    find.descendant(
      of: find.byKey(readerContentsRowKey(0)),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
