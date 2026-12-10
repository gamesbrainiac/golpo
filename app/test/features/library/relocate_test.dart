import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../support/delete_checks.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/relocate_harness.dart';
import '../../support/test_file_system.dart';

Finder _statusText(String title, String text) =>
    find.descendant(of: bookRowFinder(title), matching: find.text(text));

Future<LibraryBook> _missingDune({int percent = 40}) async {
  final dune = await testLibrary.addBook('Dune', percent: percent);
  deleteFilesOutsideTheApp(['a.mp3']);
  return dune;
}

Future<LibraryBook> _twoPartBook({int parts = 2}) {
  return testLibrary.repository.createBook(
    NewBook(
      title: 'Emma',
      files: [
        for (var i = 1; i <= parts; i++)
          NewBookFile(relativePath: 'p$i.mp3', durationMs: 1800000),
      ],
    ),
  );
}

void main() {
  group('the row of a missing book', () {
    testWidgets('shows the state and offers find and remove, not delete', (
      tester,
    ) async {
      await _missingDune();
      await _twoPartBook();
      await pumpLibraryForRelocate(tester);

      expect(_statusText('Dune', 'File missing'), findsOneWidget);

      await openRowActions(tester, 'Dune');
      expect(find.byKey(rowLocateKey), findsOneWidget);
      expect(find.byKey(rowRemoveKey), findsOneWidget);
      expect(find.byKey(rowDeleteKey), findsNothing);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();

      // A book whose files are there keeps the plain Delete.
      await openRowActions(tester, 'Emma');
      expect(find.byKey(rowDeleteKey), findsOneWidget);
      expect(find.byKey(rowLocateKey), findsNothing);
    });

    testWidgets('a partly missing book offers them too', (tester) async {
      await _twoPartBook();
      deleteFilesOutsideTheApp(['p2.mp3']);
      await pumpLibraryForRelocate(tester);

      expect(_statusText('Emma', 'Partly missing'), findsOneWidget);
      await openRowActions(tester, 'Emma');
      expect(find.byKey(rowLocateKey), findsOneWidget);
      expect(find.byKey(rowRemoveKey), findsOneWidget);
    });
  });

  group('relocate', () {
    testWidgets('keeps progress: the row is available again at the same '
        'position', (tester) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);
      expect(_statusText('Dune', 'File missing'), findsOneWidget);
      final before = await testLibrary.progress.getProgress(dune.id);

      await chooseLocate(tester, 'Dune', [pickableFile('a.mp3')]);

      expect(storedFileExists(dune, 'a.mp3'), isTrue);
      expect(_statusText('Dune', 'File missing'), findsNothing);
      expect(_statusText('Dune', '40%'), findsOneWidget);
      expect(relocateResultText(tester), contains('Reconnected "Dune"'));
      expect(find.byKey(relocateProgressKey), findsNothing);
      final row = tester.widget<BookRow>(bookRowFinder('Dune'));
      expect(row.availability?.isAvailable, isTrue);
      final after = await testLibrary.progress.getProgress(dune.id);
      expect(after!.positionMs, before!.positionMs);
      // The book is the same row with the same metadata.
      final details = await testLibrary.repository.getBook(dune.id);
      expect(details!.book.title, 'Dune');
      expect(details.files.single.relativePath, 'a.mp3');
      // The picker's staged copy is released.
      expect(relocatePicker.released, 1);
      // No temp copy is left next to the file.
      expect(
        testFileSystem.files.where(
          (f) => ImportLayout.isTempName(f.split('/').last),
        ),
        isEmpty,
      );
    });

    testWidgets('a cancelled picker changes nothing', (tester) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', null);

      expect(relocatePicker.opened, 1);
      expect(storedFileExists(dune, 'a.mp3'), isFalse);
      expect(_statusText('Dune', 'File missing'), findsOneWidget);
      expect(find.byKey(relocateResultKey), findsNothing);
    });

    testWidgets('an unsupported file is rejected with the reason', (
      tester,
    ) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('notes.txt', readable: false),
      ]);

      expect(relocateResultText(tester), contains('unsupported'));
      expect(storedFileExists(dune, 'a.mp3'), isFalse);
      expect(_statusText('Dune', 'File missing'), findsOneWidget);
      expect(relocatePicker.released, 1);
    });

    testWidgets('a file that is not audio is rejected as unreadable', (
      tester,
    ) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('a.mp3', bytes: 'plain text'.codeUnits, readable: false),
      ]);

      expect(relocateResultText(tester), contains('unreadable audio'));
      expect(storedFileExists(dune, 'a.mp3'), isFalse);
    });

    testWidgets('a file that looks different asks first; Cancel changes '
        'nothing', (tester) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('other.mp3', seconds: 90),
      ]);

      expect(find.byKey(relocateConfirmKey), findsOneWidget);
      await tester.tap(find.byKey(relocateConfirmCancelKey));
      await tester.pumpAndSettle();
      expect(storedFileExists(dune, 'a.mp3'), isFalse);
      expect(_statusText('Dune', 'File missing'), findsOneWidget);
    });

    testWidgets('a file that looks different is used once the user '
        'confirms', (tester) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('other.mp3', seconds: 90),
      ]);
      await tester.tap(find.byKey(relocateConfirmUseKey));
      await tester.pumpAndSettle();

      expect(storedFileExists(dune, 'a.mp3'), isTrue);
      expect(_statusText('Dune', '40%'), findsOneWidget);
    });

    testWidgets('a file with another name but the same length needs no '
        'question', (tester) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('Dune (copy).mp3', seconds: 3600),
      ]);

      expect(find.byKey(relocateConfirmKey), findsNothing);
      expect(storedFileExists(dune, 'a.mp3'), isTrue);
    });

    testWidgets('several picked files fill the missing parts by name and '
        'report the stray one', (tester) async {
      final emma = await _twoPartBook();
      deleteFilesOutsideTheApp(['p1.mp3', 'p2.mp3']);
      await pumpLibraryForRelocate(tester);
      expect(_statusText('Emma', 'File missing'), findsOneWidget);

      await chooseLocate(tester, 'Emma', [
        pickableFile('p2.mp3', seconds: 1800),
        pickableFile('stray.mp3', seconds: 5),
        pickableFile('p1.mp3', seconds: 1800),
      ]);

      expect(storedFileExists(emma, 'p1.mp3'), isTrue);
      expect(storedFileExists(emma, 'p2.mp3'), isTrue);
      final text = relocateResultText(tester);
      expect(text, contains('Reconnected 2 files of "Emma"'));
      expect(text, contains('"stray.mp3" does not match'));
      expect(_statusText('Emma', 'File missing'), findsNothing);
    });

    testWidgets('one of two missing parts leaves the book partly missing', (
      tester,
    ) async {
      final emma = await _twoPartBook();
      deleteFilesOutsideTheApp(['p1.mp3', 'p2.mp3']);
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Emma', [
        pickableFile('p1.mp3', seconds: 1800),
      ]);

      expect(storedFileExists(emma, 'p1.mp3'), isTrue);
      expect(storedFileExists(emma, 'p2.mp3'), isFalse);
      expect(_statusText('Emma', 'Partly missing'), findsOneWidget);
      expect(relocateResultText(tester), contains('still missing'));
    });

    testWidgets('a present file is never overwritten', (tester) async {
      final emma = await _twoPartBook(parts: 3);
      deleteFilesOutsideTheApp(['p2.mp3', 'p3.mp3']);
      testFileSystem.addFileWithBytes(
        '$testStorageRoot/Books/${emma.id}/p1.mp3',
        [1, 2, 3],
      );
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Emma', [
        pickableFile('p1.mp3', seconds: 1800),
      ]);

      expect(testFileSystem.data['$testStorageRoot/Books/${emma.id}/p1.mp3'], [
        1,
        2,
        3,
      ]);
      expect(relocateResultText(tester), contains('does not match'));
    });
  });

  group('remove', () {
    testWidgets('from the actions menu asks, then deletes through the one '
        'delete path', (tester) async {
      final dune = await _missingDune();
      seedBookFiles(dune);
      await pumpLibraryForRelocate(tester);

      await chooseRemove(tester, 'Dune');
      expect(find.byKey(deleteConfirmationKey), findsOneWidget);
      await cancelDelete(tester);
      expect(bookRowFinder('Dune'), findsOneWidget);

      await chooseRemove(tester, 'Dune');
      await confirmRemoval(tester);

      expect(bookRowFinder('Dune'), findsNothing);
      expect(await testLibrary.repository.getItem(dune.id), isNull);
      expect(await testLibrary.progress.getProgress(dune.id), isNull);
      expect(bookFilesRemain(dune), isFalse);
      expect(testLauncher.unloaded, contains(dune.id));
    });
  });

  group('the recovery dialog', () {
    testWidgets('Find the file is enabled and reconnects the book', (
      tester,
    ) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);
      await tester.tap(bookRowFinder('Dune'));
      await tester.pumpAndSettle();
      expect(find.byKey(missingFileDialogKey), findsOneWidget);

      relocatePicker.next = [pickableFile('a.mp3')];
      await tester.tap(find.byKey(missingFileLocateKey));
      await tester.pumpAndSettle();

      expect(find.byKey(missingFileDialogKey), findsNothing);
      expect(storedFileExists(dune, 'a.mp3'), isTrue);
      expect(_statusText('Dune', '40%'), findsOneWidget);
      // The book was not opened by the recovery.
      expect(testLauncher.opened, isEmpty);
    });

    testWidgets('Remove from library asks the delete confirmation', (
      tester,
    ) async {
      final dune = await _missingDune();
      await pumpLibraryForRelocate(tester);
      await tester.tap(bookRowFinder('Dune'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(missingFileRemoveKey));
      await tester.pumpAndSettle();
      expect(find.byKey(deleteConfirmationKey), findsOneWidget);
      await confirmRemoval(tester);

      expect(bookRowFinder('Dune'), findsNothing);
      expect(await testLibrary.repository.getItem(dune.id), isNull);
    });

    testWidgets('both actions are enabled and sized for touch', (tester) async {
      await _missingDune();
      await pumpLibraryForRelocate(tester);
      await tester.tap(bookRowFinder('Dune'));
      await tester.pumpAndSettle();

      for (final key in [missingFileLocateKey, missingFileRemoveKey]) {
        expect(tester.widget<TextButton>(find.byKey(key)).onPressed, isNotNull);
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  });

  group('accessibility', () {
    testWidgets('the row announces the state; the actions have spoken labels '
        'and 48 point targets', (tester) async {
      final handle = tester.ensureSemantics();
      await _missingDune();
      await pumpLibraryForRelocate(tester);

      expect(
        tester.getSemantics(bookRowFinder('Dune')).label,
        contains('file missing, cannot be played'),
      );
      expect(
        tester.getSemantics(find.byTooltip('Actions for Dune')),
        isSemantics(tooltip: 'Actions for Dune', isButton: true),
      );

      await openRowActions(tester, 'Dune');
      expect(
        tester.getSemantics(find.byKey(rowLocateKey)).label,
        'Find the file for Dune',
      );
      expect(
        tester.getSemantics(find.byKey(rowRemoveKey)).label,
        'Remove Dune from library',
      );
      for (final key in [rowLocateKey, rowRemoveKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
      }
      handle.dispose();
    });

    testWidgets('the recovery dialog actions are labelled for the book', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _missingDune();
      await pumpLibraryForRelocate(tester);
      await tester.tap(bookRowFinder('Dune'));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byKey(missingFileLocateKey)).label,
        'Find the file for Dune',
      );
      expect(
        tester.getSemantics(find.byKey(missingFileRemoveKey)).label,
        'Remove Dune from library',
      );
      handle.dispose();
    });

    testWidgets('the confirmation question has a header and a 48 point '
        'target', (tester) async {
      final handle = tester.ensureSemantics();
      await _missingDune();
      await pumpLibraryForRelocate(tester);

      await chooseLocate(tester, 'Dune', [
        pickableFile('other.mp3', seconds: 90),
      ]);

      expect(find.bySemanticsLabel('Use this file?'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(relocateConfirmUseKey)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });
  });
}
