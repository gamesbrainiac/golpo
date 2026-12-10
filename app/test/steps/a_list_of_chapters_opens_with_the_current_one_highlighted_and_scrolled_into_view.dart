import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';

/// Usage: a list of {12} chapters opens with the current one highlighted and scrolled into view
Future<void>
aListOfChaptersOpensWithTheCurrentOneHighlightedAndScrolledIntoView(
  WidgetTester tester,
  num count,
) async {
  final list = find.byKey(chapterListKey);
  expect(list, findsOneWidget);
  // The book is at its start: the first chapter is current, labelled so and
  // in view.
  expect(find.byKey(chapterRowKey(0)), findsOneWidget);
  expect(
    tester.getSemantics(find.byKey(chapterRowKey(0))).label,
    contains('current chapter'),
  );
  expect(find.byKey(chapterRowKey(1)), findsOneWidget);
  expect(
    tester.getSemantics(find.byKey(chapterRowKey(1))).label,
    isNot(contains('current chapter')),
  );
  // Every chapter is in the list: scroll to the last one.
  final last = find.byKey(chapterRowKey(count.toInt() - 1));
  await tester.scrollUntilVisible(
    last,
    400,
    scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
  );
  expect(last, findsOneWidget);
}
