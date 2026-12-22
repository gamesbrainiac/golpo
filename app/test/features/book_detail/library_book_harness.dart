// Seeds and opens the library-audiobook mode of the book detail screen for
// tests (task TXT-113): a book with chapters and a saved position, opened on
// the real router at its route.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';

/// Adds a three-chapter book of 3 hours, listened to [percent] percent.
Future<LibraryBook> seedChapteredBook({
  String title = 'Dracula',
  String? author = 'Bram Stoker',
  int? percent,
  bool many = false,
}) async {
  const hour = 3600000;
  final count = many ? 24 : 3;
  final each = 3 * hour ~/ count;
  final book = await testLibrary.repository.createBook(
    NewBook(
      title: title,
      author: author,
      files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 3 * hour)],
      chapters: [
        for (var i = 0; i < count; i++)
          NewBookChapter(
            title: many && i == 0
                ? 'A very long first chapter title that wraps'
                : 'Chapter title ${i + 1}',
            startMs: i * each,
            endMs: (i + 1) * each,
          ),
      ],
    ),
  );
  testLibrary.bookIds[title] = book.id;
  if (percent != null) {
    await testLibrary.progress.setPosition(book.id, 3 * hour * percent ~/ 100);
    await testLibrary.progress.flush();
  }
  return book;
}

/// Opens the screen of [book] straight from its route.
Future<void> openLibraryBook(
  WidgetTester tester,
  LibraryBook book, {
  List<dynamic> overrides = const [],
}) => pumpGolpoApp(
  tester,
  location: libraryBookLocation(book.id),
  overrides: [...overrides.cast()],
);
