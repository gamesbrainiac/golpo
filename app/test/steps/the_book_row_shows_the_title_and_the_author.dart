import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/library_checks.dart';

/// Usage: the book row shows the title {'Dracula'} and the author {'Bram Stoker'}
///
/// The sheet is closed by the choice, and the row has the chosen title and
/// author.
Future<void> theBookRowShowsTheTitleAndTheAuthor(
  WidgetTester tester,
  String title,
  String author,
) async {
  expect(find.byKey(candidateSheetKey), findsNothing);
  final row = tester.widget<BookRow>(bookRowFinder(title));
  expect(row.author, author);
}
