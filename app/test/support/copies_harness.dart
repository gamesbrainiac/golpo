// A library book that holds the same audiobook twice, and the way to the
// choice between its copies (task 4.10 of add-search-and-downloads).
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Key, Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart';

import 'library_harness.dart';
import 'library_reveal.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

/// The title of the book of these tests.
const twiceTitle = 'Dune';

/// Sizes of its two files.
const twiceSizes = [3 * 1024 * 1024, 2 * 1024 * 1024];

/// Chapter lengths of one copy: eight, all different, 53 minutes together.
final List<int> twiceLengths = [for (var i = 0; i < 8; i++) 240000 + i * 45000];

/// The length of one copy.
final int twiceCopyMs = twiceLengths.fold(0, (a, b) => a + b);

/// Where [name] of [book] is stored.
String twicePath(LibraryBook book, String name) =>
    '$testStorageRoot/Books/${book.id}/$name';

/// Adds the book, with its files unless they are [linked].
Future<LibraryBook> seedBookTwice({bool linked = false}) async {
  final names = ['a.m4b', 'b.m4b'];
  var at = 0;
  final book = await testLibrary.repository.createBook(
    NewBook(
      title: twiceTitle,
      author: 'Frank Herbert',
      files: [
        for (final (i, name) in names.indexed)
          NewBookFile(
            relativePath: name,
            durationMs: twiceCopyMs,
            sizeBytes: twiceSizes[i],
            link: linked
                ? LinkedLocation(
                    documentUri: 'content://docs/$name',
                    grantUri: 'content://docs/$name',
                    displayName: name,
                    modifiedAt: DateTime.utc(2026),
                  )
                : null,
          ),
      ],
      chapters: [
        for (final _ in names)
          for (final (i, length) in twiceLengths.indexed)
            NewBookChapter(
              title: 'Chapter ${i + 1}',
              startMs: at,
              endMs: at += length,
            ),
      ],
    ),
  );
  testLibrary.bookIds[twiceTitle] = book.id;
  if (!linked) {
    for (final (i, name) in names.indexed) {
      testFileSystem.addFileWithBytes(
        twicePath(book, name),
        Uint8List(twiceSizes[i]),
      );
    }
  }
  return book;
}

/// The stored book of now.
Future<BookDetails> storedTwice() async =>
    (await testLibrary.repository.getBook(testLibrary.bookIds[twiceTitle]!))!;

/// Opens the choice from the actions of the book's row.
Future<void> openCopyChoice(WidgetTester tester) async {
  if (!golpoAppPumped) await pumpGolpoApp(tester);
  await revealInLibrary(tester, find.byTooltip('Actions for $twiceTitle'));
  await tester.tap(find.byTooltip('Actions for $twiceTitle'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(rowChooseCopyKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowChooseCopyKey));
  await tester.pumpAndSettle();
  expect(find.byKey(copyChoiceKey), findsOneWidget);
}

/// Chooses the option [key] and confirms.
Future<void> confirmCopyChoice(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  // Its top: with large text an option can be higher than the window.
  await tester.tapAt(tester.getTopLeft(find.byKey(key)) + const Offset(60, 24));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(copyChoiceConfirmKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(copyChoiceConfirmKey));
  await tester.pumpAndSettle();
}
