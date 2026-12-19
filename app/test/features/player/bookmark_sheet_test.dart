// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/bookmark_sheet_test.dart
@Tags(['bookmarks'])
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/bookmark_text.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bookmark_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../theme/font_loader.dart';

Future<List<Bookmark>> _fiveBookmarks(WidgetTester tester) async {
  final service = await loadBookWithoutBookmarks(tester);
  return [
    await addBookmark(
      tester,
      service,
      const Duration(minutes: 5),
      note: 'Great quote',
    ),
    await addBookmark(tester, service, const Duration(minutes: 35)),
    for (final m in [10, 20, 40])
      await addBookmark(tester, service, Duration(minutes: m), auto: true),
  ];
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the Bookmarks control opens the sheet', (tester) async {
    await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    expect(find.byType(BookmarkSheet), findsOneWidget);
  });

  testWidgets('manual bookmarks come first, each group by position', (
    tester,
  ) async {
    final all = await _fiveBookmarks(tester);
    await openBookmarkSheet(tester);

    double top(Bookmark b) =>
        tester.getTopLeft(find.byKey(bookmarkRowKey(b.id))).dy;
    // Manual: 5:00, 35:00; automatic: 10:00, 20:00, 40:00.
    final tops = [all[0], all[1], all[2], all[3], all[4]].map(top).toList();
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('5:00'), findsOneWidget);
    expect(find.text('35:00'), findsOneWidget);
    expect(find.text('40:00'), findsOneWidget);
    // The chapter of each row: 5:00 is in the first half-hour chapter.
    Finder inSheet(String text) => find.descendant(
      of: find.byType(BookmarkSheet),
      matching: find.text(text),
    );
    expect(inSheet('Opening'), findsNWidgets(3));
    expect(inSheet('The Desert Planet'), findsNWidgets(2));
  });

  testWidgets('the list follows a bookmark added while it is open', (
    tester,
  ) async {
    final service = await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    expect(find.byKey(bookmarksEmptyKey), findsOneWidget);
    final added = await addBookmark(
      tester,
      service,
      const Duration(minutes: 3),
      note: 'Late add',
    );
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(bookmarksEmptyKey), findsNothing);
    expect(find.byKey(bookmarkRowKey(added.id)), findsOneWidget);
  });

  testWidgets('the empty state uses the spec wording', (tester) async {
    await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(find.text(bookmarksEmptyBody), findsOneWidget);
    expect(bookmarksEmptyBody, contains('Add bookmark'));
  });

  testWidgets('a row is one node with note, chapter and time', (tester) async {
    ensureScreenReader(tester);
    final all = await _fiveBookmarks(tester);
    await openBookmarkSheet(tester);
    final node = nodeOf(tester, bookmarkRowKey(all[0].id));
    expect(node.getSemanticsData().label, 'Great quote, Opening, at 5 minutes');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    // An automatic bookmark has no note: it says what it is.
    expect(
      nodeOf(tester, bookmarkRowKey(all[2].id)).getSemanticsData().label,
      'Automatic bookmark, Opening, at 10 minutes',
    );
    // Nothing inside a row is announced separately.
    expect(find.bySemanticsLabel('Great quote'), findsNothing);
    releaseScreenReader();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('rows are 44 points and show everything at ${scale}x text', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: scale);
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      // No text is cut off: nothing in the rows has an ellipsis or a line cap.
      final texts = tester.widgetList<Text>(
        find.descendant(
          of: find.byKey(bookmarkRowKey(all[0].id)),
          matching: find.byType(Text),
        ),
      );
      for (final t in texts) {
        expect(t.maxLines, isNull);
        expect(t.overflow, isNull);
      }
      if (scale == 2.0) {
        final one = tester.getSize(find.byKey(bookmarkRowKey(all[0].id)));
        expect(one.height, greaterThan(60));
      }
      for (final b in all) {
        await tester.scrollUntilVisible(
          find.byKey(bookmarkRowKey(b.id)),
          100,
          scrollable: find.descendant(
            of: find.byKey(bookmarkListKey),
            matching: find.byType(Scrollable),
          ),
        );
        final size = tester.getSize(find.byKey(bookmarkRowKey(b.id)));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(size.width, greaterThanOrEqualTo(44));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('jumping while playing keeps playing and may add an automatic '
      'bookmark where the listener was', (tester) async {
    final service = await loadBookWithoutBookmarks(tester);
    final target = await addBookmark(
      tester,
      service,
      const Duration(minutes: 20),
      note: 'Jump here',
    );
    testPlayer.clock.advance(const Duration(seconds: 60));
    await settlePlayer(tester);
    await openBookmarkSheet(tester);
    await tapBookmarkRow(tester, target);

    expect(testPlayer.backend.position, const Duration(minutes: 20));
    expect(testPlayer.backend.status.isSounding, isTrue);
    expect(find.byType(BookmarkSheet), findsNothing);
    final stored = await storedBookmarks(tester);
    expect(stored.map((b) => (b.kind, b.positionMs)), [
      (BookmarkKind.automatic, 60000),
      (BookmarkKind.manual, 1200000),
    ]);
  });

  testWidgets('jumping while paused stays paused', (tester) async {
    final service = await loadBookWithoutBookmarks(tester);
    final target = await addBookmark(
      tester,
      service,
      const Duration(minutes: 20),
    );
    await ensurePlayerOpen(tester);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(testPlayer.backend.status.isSounding, isFalse);

    await openBookmarkSheet(tester);
    await tapBookmarkRow(tester, target);

    expect(testPlayer.backend.position, const Duration(minutes: 20));
    expect(testPlayer.backend.status.isSounding, isFalse);
  });

  testWidgets('a bookmark beyond the book moves to the end and says so', (
    tester,
  ) async {
    final service = await loadBookWithoutBookmarks(tester);
    final target = await addBookmark(
      tester,
      service,
      const Duration(hours: 1, minutes: 30),
    );
    await openBookmarkSheet(tester);
    await tapBookmarkRow(tester, target);

    expect(appEngine(tester).state.position, const Duration(hours: 1));
    expect(find.text(bookmarkBeyondEndNotice), findsOneWidget);
    expect(find.byType(BookmarkSheet), findsNothing);
  });

  testWidgets('a bookmark at the very end is a plain jump', (tester) async {
    final service = await loadBookWithoutBookmarks(tester);
    final target = await addBookmark(tester, service, const Duration(hours: 1));
    await openBookmarkSheet(tester);
    await tapBookmarkRow(tester, target);
    expect(find.text(bookmarkBeyondEndNotice), findsNothing);
  });

  group('edit and delete', () {
    testWidgets('a note is saved, trimmed, and cleared when empty', (
      tester,
    ) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await editNoteInSheet(tester, all[0], '  Revisit  ');
      expect(
        (await storedBookmarks(tester)).any((b) => b.note == 'Revisit'),
        isTrue,
      );
      await editNoteInSheet(tester, all[0], '');
      final stored = await storedBookmarks(tester);
      expect(stored.firstWhere((b) => b.id == all[0].id).note, isNull);
      // Clearing a note keeps a manual bookmark manual.
      expect(
        stored.firstWhere((b) => b.id == all[0].id).kind,
        BookmarkKind.manual,
      );
    });

    testWidgets('cancel leaves the note alone', (tester) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await tester.tap(find.byKey(bookmarkEditKey(all[0].id)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(bookmarkNoteFieldKey), 'Nope');
      await tester.tap(find.byKey(bookmarkNoteCancelKey));
      await tester.pumpAndSettle();
      expect(find.text('Great quote'), findsOneWidget);
      expect(find.text('Nope'), findsNothing);
    });

    testWidgets('the field stops at the longest note', (tester) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await tester.tap(find.byKey(bookmarkEditKey(all[0].id)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(bookmarkNoteFieldKey),
        'x' * (BookmarkService.maxNoteLength + 20),
      );
      final field = tester.widget<TextField>(find.byKey(bookmarkNoteFieldKey));
      expect(field.controller!.text.length, BookmarkService.maxNoteLength);
    });

    testWidgets('a note on an automatic bookmark makes it manual', (
      tester,
    ) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await tester.tap(find.byKey(bookmarkEditKey(all[2].id)));
      await tester.pumpAndSettle();
      expect(find.text(bookmarkNoteAutoHint), findsOneWidget);
      await tester.enterText(find.byKey(bookmarkNoteFieldKey), 'Keep');
      await tester.tap(find.byKey(bookmarkNoteSaveKey));
      await tester.pumpAndSettle();
      final stored = (await storedBookmarks(tester))
          .firstWhere((b) => b.id == all[2].id);
      expect(stored.kind, BookmarkKind.manual);
      expect(stored.note, 'Keep');
    });

    testWidgets('undo is offered for 5 seconds, then the delete stands', (
      tester,
    ) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await deleteInSheet(tester, all[0]);
      expect(find.byKey(bookmarkRowKey(all[0].id)), findsNothing);
      expect(find.byKey(bookmarkUndoKey), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.byKey(bookmarkUndoKey), findsOneWidget);
      await tester.pump(const Duration(seconds: 1, milliseconds: 1));
      expect(find.byKey(bookmarkUndoKey), findsNothing);
      expect(
        (await storedBookmarks(tester)).any((b) => b.id == all[0].id),
        isFalse,
      );
    });

    testWidgets('undo restores the same bookmark', (tester) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await deleteInSheet(tester, all[2]);
      await tester.tap(find.byKey(bookmarkUndoKey));
      await tester.pumpAndSettle();
      expect(await storedBookmarks(tester), containsAll(all));
      expect(find.byKey(bookmarkRowKey(all[2].id)), findsOneWidget);
    });

    testWidgets('closing the sheet keeps the delete and a later timer is '
        'harmless', (tester) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await deleteInSheet(tester, all[0]);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkSheet), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(
        (await storedBookmarks(tester)).any((b) => b.id == all[0].id),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second delete replaces the offer; the first stays gone', (
      tester,
    ) async {
      final all = await _fiveBookmarks(tester);
      await openBookmarkSheet(tester);
      await deleteInSheet(tester, all[0]);
      await deleteInSheet(tester, all[1]);
      await tester.tap(find.byKey(bookmarkUndoKey));
      await tester.pumpAndSettle();
      final ids = (await storedBookmarks(tester)).map((b) => b.id);
      expect(ids, contains(all[1].id));
      expect(ids, isNot(contains(all[0].id)));
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('actions are labelled, reachable and 44 points at '
          '${scale}x text', (tester) async {
        useDevice(tester, phone, textScale: scale);
        ensureScreenReader(tester);
        final all = await _fiveBookmarks(tester);
        await openBookmarkSheet(tester);
        for (final key in [
          bookmarkEditKey(all[0].id),
          bookmarkDeleteKey(all[0].id),
        ]) {
          await tester.scrollUntilVisible(
            find.byKey(key),
            100,
            scrollable: find.descendant(
              of: find.byKey(bookmarkListKey),
              matching: find.byType(Scrollable),
            ),
          );
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(44));
          expect(size.width, greaterThanOrEqualTo(44));
        }
        expect(
          find.bySemanticsLabel('Edit note of Great quote'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Delete Great quote'), findsOneWidget);
        await deleteInSheet(tester, all[0]);
        expect(find.bySemanticsLabel(bookmarkUndoLabel), findsOneWidget);
        expect(tester.takeException(), isNull);
        releaseScreenReader();
      });
    }
  });

  testWidgets('bookmark sheet, light theme', tags: ['golden'], (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await _fiveBookmarks(tester);
    await openBookmarkSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/bookmark_sheet_light.png'),
    );
  });

  testWidgets('bookmark sheet at 200% text', tags: ['golden'], (tester) async {
    useDevice(tester, phone, textScale: 2);
    await _fiveBookmarks(tester);
    await openBookmarkSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/bookmark_sheet_text_200.png'),
    );
  });

  testWidgets('bookmark sheet empty state', tags: ['golden'], (tester) async {
    await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/bookmark_sheet_empty.png'),
    );
  });
}
