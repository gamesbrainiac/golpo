import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';

import '../support/candidate_harness.dart';
import '../support/library_checks.dart';

/// Usage: the book row shows the chosen candidate's cover
///
/// The cover shown is the bytes the host downloaded for the candidate,
/// stored as the book's own cover through the editor.
Future<void> theBookRowShowsTheChosenCandidatesCover(
  WidgetTester tester,
) async {
  final cover = tester.widget<BookCover>(
    find.descendant(
      of: bookRowFinder('Dracula'),
      matching: find.byType(BookCover),
    ),
  );
  expect(cover.imageBytes, testCoverBytes);
  expect(fakeDetails.coverRequests, isNotEmpty);
}
