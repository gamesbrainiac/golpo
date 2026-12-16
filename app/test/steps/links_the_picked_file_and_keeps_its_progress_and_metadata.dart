import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/linked_relocate_harness.dart';

/// Usage: {'Dune'} links the picked file and keeps its progress and metadata
Future<void> linksThePickedFileAndKeepsItsProgressAndMetadata(
  WidgetTester tester,
  String param1,
) async {
  final id = testLibrary.bookIds[param1]!;
  final book = (await testLibrary.repository.getBook(id))!;
  final link = book.files.single.link!;
  expect(link.documentUri, newLinkedUri);
  expect(link.grantUri, newLinkedUri);
  expect(book.book.title, param1);
  expect(book.book.author, 'Frank Herbert');
  expect(
    (await testLibrary.progress.getProgress(id))!.positionMs,
    3600000 * 40 ~/ 100,
  );
  expect(
    tester.widget<BookRow>(bookRowFinder(param1)).availability?.status,
    isNot(AvailabilityStatus.missing),
  );
  expect(
    find.descendant(of: bookRowFinder(param1), matching: find.text('40%')),
    findsOneWidget,
  );
}
