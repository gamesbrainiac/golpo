import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../support/delete_checks.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/test_file_system.dart';

void main() {
  group('confirmation', () {
    testWidgets('says the audio files are removed from the device', (
      tester,
    ) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');

      final text = confirmationText(tester);
      expect(text, contains('Delete book "Dune"?'));
      expect(text, contains('deletes its audio files from this device'));
      expect(text, contains('cannot be undone'));
      expect(find.byKey(deleteConfirmKey), findsOneWidget);
      expect(bookFilesRemain(dune), isTrue);
    });

    testWidgets('focuses the safe action and labels the destructive one', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpLibraryForDelete(tester);
      await chooseDelete(tester, 'Dune');

      final cancel = tester.widget<TextButton>(find.byKey(deleteCancelKey));
      expect(cancel.autofocus, isTrue);
      expect(
        tester.getSemantics(find.byKey(deleteConfirmKey)),
        matchesSemantics(
          label: 'Delete book "Dune" and its files',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      expect(
        tester.getSize(find.byKey(deleteConfirmKey)).height,
        greaterThanOrEqualTo(44),
      );
    });

    testWidgets('a folder states how many books and folders go', (
      tester,
    ) async {
      final lib = testLibrary;
      final scifi = await lib.addFolder('Sci-fi');
      await lib.addBooks(3, parentId: scifi.id);
      final inner = await lib.addFolder('Space', parentId: scifi.id);
      await lib.addBook('Dune', parentId: inner.id);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Sci-fi');

      final text = confirmationText(tester);
      expect(text, contains('Delete folder "Sci-fi"?'));
      expect(text, contains('4 books and 1 folder'));
      expect(text, contains('audio files from this device'));
      expect(testFileSystem.deleted, isEmpty);
      expect(folderRowFinder('Sci-fi'), findsOneWidget);
    });

    testWidgets('an empty folder says so', (tester) async {
      await testLibrary.addFolder('Empty');
      await pumpLibraryForDelete(tester);
      await chooseDelete(tester, 'Empty');
      expect(confirmationText(tester), contains('empty folder "Empty"'));
    });

    testWidgets('a folder with one book uses the singular', (tester) async {
      final lib = testLibrary;
      final f = await lib.addFolder('One');
      await lib.addBook('Dune', parentId: f.id);
      await pumpLibraryForDelete(tester);
      await chooseDelete(tester, 'One');
      expect(confirmationText(tester), contains('1 book inside it'));
    });
  });

  group('row action', () {
    testWidgets('is a labelled control of at least 44 points', (tester) async {
      await testLibrary.addBook('Dune');
      await pumpLibraryForDelete(tester);

      final action = find.byTooltip('Actions for Dune');
      expect(action, findsOneWidget);
      final size = tester.getSize(action);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(
        tester.getSemantics(action),
        isSemantics(tooltip: 'Actions for Dune', isButton: true),
      );
    });
  });

  group('cancel', () {
    testWidgets('keeps the book, its files and the player', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      await cancelDelete(tester);

      expect(find.byKey(deleteConfirmationKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(bookFilesRemain(dune), isTrue);
      expect(testFileSystem.deleted, isEmpty);
      expect(testLauncher.unloaded, isEmpty);
    });

    testWidgets('dismissing the dialog also changes nothing', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      expect(find.byKey(deleteConfirmationKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(testFileSystem.deleted, isEmpty);
    });
  });

  group('confirm', () {
    testWidgets('removes the row, the files and the cover', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      final emma = await testLibrary.addBook('Emma');
      seedBookFiles(dune);
      seedBookFiles(emma);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      await confirmDelete(tester);

      expect(bookRowFinder('Dune'), findsNothing);
      expect(bookRowFinder('Emma'), findsOneWidget);
      expect(bookFilesRemain(dune), isFalse);
      expect(bookFilesRemain(emma), isTrue);
      expect(find.byKey(deleteFailureKey), findsNothing);
      expect(await testLibrary.repository.getItem(dune.id), isNull);
    });

    testWidgets('a folder takes its books and subfolders along', (
      tester,
    ) async {
      final lib = testLibrary;
      final scifi = await lib.addFolder('Sci-fi');
      final inner = await lib.addFolder('Space', parentId: scifi.id);
      final a = await lib.addBook('Dune', parentId: scifi.id);
      final b = await lib.addBook('Solaris', parentId: inner.id);
      final keep = await lib.addBook('Emma');
      for (final book in [a, b, keep]) {
        seedBookFiles(book);
      }
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Sci-fi');
      await confirmDelete(tester);

      expect(folderRowFinder('Sci-fi'), findsNothing);
      expect(bookRowFinder('Emma'), findsOneWidget);
      expect(bookFilesRemain(a), isFalse);
      expect(bookFilesRemain(b), isFalse);
      expect(bookFilesRemain(keep), isTrue);
      expect(await lib.repository.getItem(inner.id), isNull);
    });
  });

  group('the player', () {
    testWidgets('unloads the book before any file is removed', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      final unloadedAtFirstDelete = <int>[];
      testFileSystem.onDelete = (_) =>
          unloadedAtFirstDelete.add(testLauncher.unloaded.length);
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      expect(testLauncher.unloaded, isEmpty, reason: 'not before confirming');
      await confirmDelete(tester);

      expect(testLauncher.unloaded, [dune.id]);
      expect(unloadedAtFirstDelete, isNotEmpty);
      expect(unloadedAtFirstDelete.every((n) => n == 1), isTrue);
    });

    testWidgets('a folder holding the loaded book unloads it first', (
      tester,
    ) async {
      final lib = testLibrary;
      final scifi = await lib.addFolder('Sci-fi');
      final inner = await lib.addFolder('Space', parentId: scifi.id);
      final dune = await lib.addBook('Dune', parentId: inner.id);
      final other = await lib.addBook('Solaris', parentId: scifi.id);
      seedBookFiles(dune);
      seedBookFiles(other);
      final unloadedAtDelete = <int>[];
      testFileSystem.onDelete = (_) =>
          unloadedAtDelete.add(testLauncher.unloaded.length);
      await pumpLibraryForDelete(tester);
      // The player has the book open.
      await testLauncher.open(dune.id);

      await chooseDelete(tester, 'Sci-fi');
      await confirmDelete(tester);

      expect(testLauncher.unloaded, containsAll([dune.id, other.id]));
      expect(bookFilesRemain(dune), isFalse);
      // Every book is unloaded before the first file is touched.
      expect(unloadedAtDelete, isNotEmpty);
      expect(unloadedAtDelete.every((n) => n == 2), isTrue);
    });
  });

  group('failure', () {
    testWidgets('names the book, keeps it listed and keeps its files', (
      tester,
    ) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      testFileSystem.failDeleteContaining.add('Books/${dune.id}');
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      await confirmDelete(tester);

      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(deleteFailureKey),
          matching: find.textContaining('Could not delete "Dune"'),
        ),
        findsOneWidget,
      );
      expect(await testLibrary.repository.getItem(dune.id), isNotNull);
    });

    testWidgets('a folder failure names the book that could not go', (
      tester,
    ) async {
      final lib = testLibrary;
      final scifi = await lib.addFolder('Sci-fi');
      final dune = await lib.addBook('Dune', parentId: scifi.id);
      seedBookFiles(dune);
      testFileSystem.failDeleteContaining.add('Books/${dune.id}');
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Sci-fi');
      await confirmDelete(tester);

      expect(folderRowFinder('Sci-fi'), findsOneWidget);
      expect(find.textContaining('Could not delete "Dune"'), findsOneWidget);
    });

    testWidgets('a cover that stays is reported as leftovers', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      seedBookFiles(dune);
      testFileSystem.failDeleteContaining.add('Covers/');
      await pumpLibraryForDelete(tester);

      await chooseDelete(tester, 'Dune');
      await confirmDelete(tester);

      expect(bookRowFinder('Dune'), findsNothing);
      expect(
        find.textContaining('some files could not be removed'),
        findsOneWidget,
      );
    });
  });

  test('messages', () {
    expect(deleteResultMessage(const DeleteCompleted(['a']), 'Dune'), isNull);
    expect(
      deleteResultMessage(
        const DeleteFailed(bookId: 'a', bookTitle: 'Dune', reason: 'x'),
        'Sci-fi',
      ),
      contains('"Dune"'),
    );
  });
}
