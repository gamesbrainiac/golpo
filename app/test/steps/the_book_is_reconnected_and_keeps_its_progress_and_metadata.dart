import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/relocate_harness.dart';

/// Usage: the book is reconnected and keeps its progress and metadata
///
/// The file is back in the book's directory, the row is playable again at
/// the saved 40 percent, and the title, author and position are unchanged.
Future<void> theBookIsReconnectedAndKeepsItsProgressAndMetadata(
  WidgetTester tester,
) async {
  final id = testLibrary.bookIds[missingBookTitle]!;
  final book = (await testLibrary.repository.getBook(id))!;
  expect(storedFileExists(book.book, 'a.mp3'), isTrue);
  expect(
    tester
        .widget<BookRow>(bookRowFinder(missingBookTitle))
        .availability
        ?.status,
    isNot(AvailabilityStatus.missing),
  );
  expect(
    find.descendant(
      of: bookRowFinder(missingBookTitle),
      matching: find.text('40%'),
    ),
    findsOneWidget,
  );
  expect(book.book.title, missingBookTitle);
  expect(book.book.author, 'Frank Herbert');
  expect(
    (await testLibrary.progress.getProgress(id))!.positionMs,
    3600000 * 40 ~/ 100,
  );
}
