import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';

/// Usage: a list of the {3} chapters opens with the current chapter highlighted
Future<void> aListOfTheChaptersOpensWithTheCurrentChapterHighlighted(
  WidgetTester tester,
  num param1,
) async {
  final handle = tester.ensureSemantics();
  expect(find.byKey(readerContentsListKey), findsOneWidget);
  final n = param1.toInt();
  for (var i = 0; i < n; i++) {
    expect(find.byKey(readerContentsRowKey(i)), findsOneWidget);
  }
  expect(find.byKey(readerContentsRowKey(n)), findsNothing);
  // The current chapter is marked in words, not by colour alone.
  expect(
    tester.getSemantics(find.byKey(readerContentsRowKey(0))).label,
    endsWith('current chapter'),
  );
  expect(
    tester.getSemantics(find.byKey(readerContentsRowKey(1))).label,
    isNot(contains('current chapter')),
  );
  handle.dispose();
}
