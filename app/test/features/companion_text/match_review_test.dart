// The Review chapter matches screen (task 3.9 of add-companion-texts): rows,
// markers, the picker, edits (set, No match, taken, an automatic row losing
// its chapter), Reset to automatic, states, accessibility, goldens and the
// 1,000 x 1,000 laziness. Most cases run a fake port; the last group runs the
// real composition (EPUB linked to a book with chapters).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/companion_text_wiring_rig.dart';
import '../../support/fake_chapter_review_port.dart';
import '../../support/match_review_harness.dart';
import '../../theme/font_loader.dart';

Finder get _listScrollable => find.descendant(
  of: find.byKey(chapterMatchesListKey),
  matching: find.byType(Scrollable),
);

Finder get _pickerScrollable => find.descendant(
  of: find.byKey(chapterPickerKey),
  matching: find.byType(Scrollable),
);

/// [text] on the screen (not the card page under it).
Finder _onScreen(String text) => find.descendant(
  of: find.byKey(chapterMatchesListKey),
  matching: find.text(text),
);

Future<void> _toTop(WidgetTester tester) async {
  await tester.drag(_listScrollable, const Offset(0, 100000));
  await tester.pumpAndSettle();
}

Future<void> _openPicker(WidgetTester tester, int audio) async {
  final row = find.byKey(chapterMatchRowKey(audio));
  await tester.scrollUntilVisible(
    row,
    1000,
    scrollable: _listScrollable,
    maxScrolls: 200,
  );
  await tester.tap(row);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Scrolls the picker to the entry of text chapter [index] and taps it.
Future<void> _choose(
  WidgetTester tester,
  Finder entry, {
  double delta = 200,
}) async {
  if (entry.evaluate().isEmpty) {
    // The list is lazy: scroll towards the entry, whichever way it is.
    await tester.scrollUntilVisible(
      entry,
      delta,
      scrollable: _pickerScrollable,
      maxScrolls: 500,
    );
  }
  await tester.ensureVisible(entry);
  await tester.pump();
  await tester.tap(entry);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  setUpAll(loadGolpoFonts);

  group('the list', () {
    testWidgets('header: titles and the same summary sentence as the card', (
      tester,
    ) async {
      final port = reviewPort(uncertain: {2, 6, 9}, none: {20, 21, 22, 23});
      await pumpReview(tester, port, openScreen: false);
      expect(
        find.text('20 of 24 audio chapters matched, 3 to check'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(companionReviewKey));
      await tester.pumpAndSettle();
      expect(_onScreen('The Test Book'), findsOneWidget);
      expect(_onScreen('Test Book (EPUB)'), findsOneWidget);
      expect(
        _onScreen('20 of 24 audio chapters matched, 3 to check'),
        findsOneWidget,
      );
    });

    testWidgets('a row: number, audio title, text title, markers in words', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final port = reviewPort(uncertain: {2}, manual: {1}, none: {3});
      await pumpReview(tester, port);
      expect(find.text('2. Chapter 2'), findsOneWidget);
      expect(find.text('Text chapter 2'), findsOneWidget);
      expect(find.text(ChapterReviewText.toCheck), findsOneWidget);
      expect(find.text(ChapterReviewText.changedByYou), findsOneWidget);
      expect(find.text(ChapterReviewText.notMatched), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Audio chapter 3, Chapter 3, matched to text chapter, Text chapter 3, to check',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Audio chapter 2, Chapter 2, matched to text chapter, Text chapter 2, '
          'changed by you',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Audio chapter 4, Chapter 4, not matched'),
        findsOneWidget,
      );
      final node = tester.getSemantics(find.byKey(chapterMatchRowKey(2)));
      expect(node.hint, 'Change match');
      expect(node.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    testWidgets('1,000 x 1,000: rows and picker entries build lazily', (
      tester,
    ) async {
      final port = reviewPort(audio: 1000);
      await pumpReview(tester, port);
      final built = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('chapter-match-row:'),
      );
      expect(built.evaluate().length, lessThan(40));
      await _openPicker(tester, 0);
      final entries = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('chapter-picker:'),
      );
      expect(entries.evaluate().length, lessThan(40));
      expect(entries.evaluate().length, greaterThan(0));
    });

    testWidgets('no chapters: the sentences and no rows', (tester) async {
      final port = FakeReviewPort(
        rows: reviewRows(1, textCount: 0),
        meta: reviewMeta(
          audioTitles: const ['Book'],
          textTitles: numberedTitles(5),
          noChapters: true,
        ),
      );
      await pumpReview(tester, port);
      expect(_onScreen('This audiobook has no chapters'), findsOneWidget);
      expect(find.text(ChapterReviewText.noChaptersExplained), findsOneWidget);
      expect(find.byKey(chapterMatchRowKey(0)), findsNothing);
    });

    testWidgets('order only and over limit say so', (tester) async {
      final order = reviewPort(audio: 3);
      order.meta = reviewMeta(
        audioTitles: numberedTitles(3),
        textTitles: numberedTitles(3),
        orderOnly: true,
      );
      await pumpReview(tester, order);
      expect(
        _onScreen('3 of 3 audio chapters matched (matched by order)'),
        findsOneWidget,
      );
      expect(find.text(ChapterReviewText.orderOnly), findsOneWidget);
    });

    testWidgets('over limit', (tester) async {
      final port = reviewPort(audio: 3);
      port.meta = reviewMeta(
        audioTitles: numberedTitles(3),
        textTitles: numberedTitles(3),
        overLimit: true,
      );
      await pumpReview(tester, port);
      expect(find.text(ChapterReviewText.overLimit), findsOneWidget);
    });

    testWidgets('dropped manual matches: the notice once, announced once', (
      tester,
    ) async {
      final port = reviewPort(audio: 3)..dropped = 2;
      final rig = await pumpReview(tester, port);
      expect(find.text('2 manual matches were dropped'), findsOneWidget);
      expect(
        rig.said.where((s) => s == '2 manual matches were dropped'),
        hasLength(1),
      );
    });
  });

  group('the picker', () {
    testWidgets('lists No match and every chapter; marks the current one and '
        'the chapters other rows use', (tester) async {
      final semantics = tester.ensureSemantics();
      final port = reviewPort(audio: 8, manual: {3});
      await pumpReview(tester, port);
      await _openPicker(tester, 5);
      expect(find.byKey(chapterPickerNoMatchKey), findsOneWidget);
      expect(find.text('Current match'), findsOneWidget);
      expect(find.text('Set by you for audio chapter 4'), findsOneWidget);
      expect(find.text('Matched to audio chapter 1'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Chapter 6 of 8, Text chapter 6, Current match'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('choose a chapter: saved as manual; summary and card follow', (
      tester,
    ) async {
      final port = reviewPort();
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 4);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      expect(port.calls, contains('set:4:5'));
      expect(port.rows[4].manual, isTrue);
      expect(port.rows[4].text, 5);
      expect(
        find.descendant(
          of: find.byKey(chapterMatchRowKey(4)),
          matching: find.text('Text chapter 6'),
        ),
        findsOneWidget,
      );
      expect(
        rig.said.last,
        contains('Audio chapter 5 matched to Text chapter 6'),
      );
      // The later chapters moved with it; the last one finds no chapter.
      expect(port.rows[5].text, 6);
      expect(port.rows[23].text, isNull);
      expect(
        rig.said.last,
        contains(
          '18 later chapters moved too. 1 other chapter now has no match',
        ),
      );
      // The card behind says 23 of 24.
      rig.router.pop();
      await tester.pumpAndSettle();
      expect(find.text('23 of 24 audio chapters matched'), findsOneWidget);
    });

    testWidgets('No match: unmatched and manual', (tester) async {
      final port = reviewPort(
        audioTitles: ['Opening credits', ...numberedTitles(23)],
      );
      await pumpReview(tester, port);
      await _openPicker(tester, 0);
      await _choose(tester, find.byKey(chapterPickerNoMatchKey));
      expect(port.calls, contains('none:0'));
      expect(port.rows[0].text, isNull);
      expect(port.rows[0].manual, isTrue);
      expect(
        find.descendant(
          of: find.byKey(chapterMatchRowKey(0)),
          matching: find.text(ChapterReviewText.notMatched),
        ),
        findsOneWidget,
      );
      await _toTop(tester);
      expect(_onScreen('23 of 24 audio chapters matched'), findsOneWidget);
    });

    testWidgets('a chapter another manual row holds: the sentence, no change', (
      tester,
    ) async {
      final port = reviewPort(manual: {2});
      final rig = await pumpReview(tester, port);
      final before = [...port.rows];
      await _openPicker(tester, 7);
      await _choose(tester, find.byKey(chapterPickerEntryKey(2)), delta: -200);
      expect(find.text(ChapterReviewText.taken(3)), findsOneWidget);
      expect(rig.said.last, ChapterReviewText.taken(3));
      expect(port.rows.map((r) => r.text), before.map((r) => r.text));
      expect(port.rows[7].manual, isFalse);
    });

    testWidgets('opens near the current chapter of a long list', (
      tester,
    ) async {
      final port = reviewPort(audio: 500);
      await pumpReview(tester, port);
      await _openPicker(tester, 400);
      expect(find.byKey(chapterPickerEntryKey(400)), findsOneWidget);
      expect(find.byKey(chapterPickerEntryKey(0)), findsNothing);
    });

    test('the likely chapter of an unmatched row follows its neighbour', () {
      final rows = reviewRows(10, none: {5, 6});
      expect(likelyTextChapter(rows, 5, 10), 5);
      expect(likelyTextChapter(rows, 6, 10), 6);
      expect(likelyTextChapter(reviewRows(3, none: {0}), 0, 3), 0);
    });

    testWidgets('a failed save says so and the row works again', (
      tester,
    ) async {
      final port = reviewPort();
      await pumpReview(tester, port);
      port.editError = StateError('disk');
      await _openPicker(tester, 1);
      await _choose(tester, find.byKey(chapterPickerEntryKey(9)));
      expect(find.text(ChapterReviewText.saveFailed), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await _openPicker(tester, 1);
      expect(find.byKey(chapterPickerKey), findsOneWidget);
    });

    testWidgets('the row being saved is disabled; a second tap is not lost '
        'silently', (tester) async {
      final port = reviewPort();
      await pumpReview(tester, port);
      port.hold = Completer<void>();
      await _openPicker(tester, 1);
      await _choose(tester, find.byKey(chapterPickerEntryKey(9)));
      expect(find.text(ChapterReviewText.saving), findsNothing);
      final node = tester.getSemantics(find.byKey(chapterMatchRowKey(1)));
      expect(node.flagsCollection.isEnabled, Tristate.isFalse);
      expect(node.label, endsWith(ChapterReviewText.saving));
      port.hold!.complete();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .getSemantics(find.byKey(chapterMatchRowKey(1)))
            .flagsCollection
            .isEnabled,
        Tristate.isTrue,
      );
    });
  });

  group('a correction moves the later chapters', () {
    Finder bar(String text) => find.descendant(
      of: find.byKey(chapterMatchesUndoBarKey),
      matching: find.text(text),
    );

    testWidgets('the bar says how many and stays; Undo gives the rows back '
        'and the card follows', (tester) async {
      final port = reviewPort(manual: {1});
      final before = port.rows;
      final rig = await pumpReview(tester, port);
      expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
      await _openPicker(tester, 4);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      const sentence =
          'Audio chapter 5 changed. 18 later chapters moved too. '
          '1 other chapter now has no match.';
      expect(bar(sentence), findsOneWidget);
      expect(rig.said.last, contains(ChapterReviewText.undoWhere));

      // No time limit, and a refresh underneath or another row changes
      // nothing.
      await tester.pump(const Duration(hours: 1));
      port.emitChange();
      await tester.pumpAndSettle();
      await _openPicker(tester, 9);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(bar(sentence), findsOneWidget);
      expect(
        tester.getSize(find.byKey(chapterMatchesUndoKey)).height,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(find.byKey(chapterMatchesUndoKey));
      await tester.pumpAndSettle();
      expect(port.rows, before);
      expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
      expect(rig.said.last, 'Change undone. 24 of 24 audio chapters matched');
      rig.router.pop();
      await tester.pumpAndSettle();
      expect(find.text('24 of 24 audio chapters matched'), findsOneWidget);
    });

    testWidgets('one chapter, and none', (tester) async {
      final port = reviewPort(audio: 4, text: 9);
      await pumpReview(tester, port);
      await _openPicker(tester, 2);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      expect(
        bar('Audio chapter 3 changed. 1 later chapter moved too.'),
        findsOneWidget,
      );
      await _openPicker(tester, 3);
      await _choose(tester, find.byKey(chapterPickerNoMatchKey));
      expect(bar('Audio chapter 4 changed.'), findsOneWidget);
    });

    testWidgets('a reset or a change underneath takes the bar away', (
      tester,
    ) async {
      final port = reviewPort();
      await pumpReview(tester, port);
      await _openPicker(tester, 4);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      port.rows = reviewRows(24, uncertain: {3});
      port.emitChange();
      await tester.pumpAndSettle();
      expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);

      await _openPicker(tester, 4);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
      await tester.pumpAndSettle();
      expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
    });

    testWidgets('an Undo that fails can be tried again; one that comes too '
        'late says so', (tester) async {
      final port = reviewPort();
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 4);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      port.editError = StateError('disk');
      await tester.tap(find.byKey(chapterMatchesUndoKey));
      await tester.pumpAndSettle();
      expect(rig.said.last, ChapterReviewText.undoFailed);
      expect(find.byKey(chapterMatchesUndoBarKey), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      port.rows = reviewRows(24);
      await tester.tap(find.byKey(chapterMatchesUndoKey));
      await tester.pumpAndSettle();
      expect(rig.said.last, ChapterReviewText.undoExpired);
      expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
    });
  });

  group('reset to automatic', () {
    testWidgets('disabled with its reason when nothing is manual', (
      tester,
    ) async {
      final port = reviewPort();
      await pumpReview(tester, port);
      final button = tester.widget<OutlinedButton>(
        find.byKey(chapterMatchesResetKey),
      );
      expect(button.onPressed, isNull);
      expect(find.byKey(chapterMatchesResetReasonKey), findsOneWidget);
    });

    testWidgets('a confirmation names the count; Cancel is focused and keeps '
        'everything', (tester) async {
      final port = reviewPort(manual: {1, 2});
      await pumpReview(tester, port);
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      expect(find.byKey(chapterMatchesResetDialogKey), findsOneWidget);
      expect(find.textContaining('2 changes you made'), findsOneWidget);
      final cancel = tester.widget<TextButton>(
        find.byKey(chapterMatchesResetCancelKey),
      );
      expect(cancel.autofocus, isTrue);
      await tester.tap(find.byKey(chapterMatchesResetCancelKey));
      await tester.pumpAndSettle();
      expect(port.calls, isNot(contains('reset')));
    });

    testWidgets('confirm: manual rows are gone, the summary is announced', (
      tester,
    ) async {
      final port = reviewPort(manual: {1, 2});
      final rig = await pumpReview(tester, port);
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
      await tester.pumpAndSettle();
      expect(port.calls, contains('reset'));
      expect(find.text(ChapterReviewText.changedByYou), findsNothing);
      expect(
        rig.said.last,
        'Matches reset to automatic. 24 of 24 audio chapters matched',
      );
    });
  });

  group('robustness', () {
    testWidgets('a failed load says so, never blank; Retry loads again', (
      tester,
    ) async {
      final port = reviewPort(audio: 3)..loadError = StateError('db');
      await pumpReview(tester, port);
      expect(find.text(ChapterReviewText.loadFailed), findsOneWidget);
      port.loadError = null;
      await tester.tap(find.byKey(chapterMatchesRetryKey));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(chapterMatchRowKey(0)), findsOneWidget);
    });

    testWidgets('a re-match underneath refreshes the list and keeps the '
        'scroll position', (tester) async {
      final port = reviewPort(audio: 200);
      await pumpReview(tester, port);
      await tester.scrollUntilVisible(
        find.byKey(chapterMatchRowKey(60)),
        300,
        scrollable: _listScrollable,
      );
      final before = tester
          .state<ScrollableState>(_listScrollable)
          .position
          .pixels;
      port.rows = reviewRows(200, textCount: 200, uncertain: {60});
      port.emitChange();
      await tester.pump();
      await tester.pump();
      final after = tester
          .state<ScrollableState>(_listScrollable)
          .position
          .pixels;
      expect(after, before);
      expect(find.text(ChapterReviewText.toCheck), findsWidgets);
    });

    testWidgets('leaving and returning shows the stored state', (tester) async {
      final port = reviewPort();
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 2);
      await _choose(tester, find.byKey(chapterPickerEntryKey(10)));
      rig.router.pop();
      await tester.pumpAndSettle();
      unawaited(rig.router.push(chapterMatchesLocation('b1')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(chapterMatchRowKey(2)),
          matching: find.text('Text chapter 11'),
        ),
        findsOneWidget,
      );
    });
  });

  group('the card action', () {
    testWidgets('shown with a summary; opens the screen', (tester) async {
      final port = reviewPort(uncertain: {1});
      await pumpReview(tester, port, openScreen: false);
      expect(find.byKey(companionReviewKey), findsOneWidget);
      await tester.tap(find.byKey(companionReviewKey));
      await tester.pumpAndSettle();
      expect(find.byKey(chapterMatchesListKey), findsOneWidget);
    });
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('goldens at 200% on 320 pt, $theme', () {
      testWidgets('the screen with mixed states', (tester) async {
        final semantics = tester.ensureSemantics();
        final port = reviewPort(
          audio: 8,
          uncertain: {2, 3},
          manual: {1},
          none: {5},
        );
        await pumpReview(
          tester,
          port,
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/review_screen_$theme.png'),
        );
        semantics.dispose();
      });

      testWidgets('the screen after a correction', (tester) async {
        final semantics = tester.ensureSemantics();
        final port = reviewPort(audio: 24);
        await pumpReview(
          tester,
          port,
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        await _openPicker(tester, 1);
        await _choose(tester, find.byKey(chapterPickerEntryKey(2)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/review_moved_$theme.png'),
        );
        semantics.dispose();
      });

      testWidgets('the picker', (tester) async {
        final semantics = tester.ensureSemantics();
        final port = reviewPort(audio: 8, manual: {3});
        await pumpReview(
          tester,
          port,
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        await _openPicker(tester, 5);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/review_picker_$theme.png'),
        );
        semantics.dispose();
      });
    });
  }

  group('the real composition', () {
    test('link an EPUB, change a row, set No match, hit "taken", reset: the '
        'summary follows each change', () async {
      final rig = await CompanionWiringRig.start();
      addTearDown(rig.close);
      await rig.launch();
      final repository = await rig.container.read(
        libraryRepositoryProvider.future,
      );
      final book = await repository.createBook(
        const NewBook(
          title: wiringEpubTitle,
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
          chapters: [
            NewBookChapter(title: 'Chapter One', startMs: 0, endMs: 1800000),
            NewBookChapter(
              title: 'Chapter Two',
              startMs: 1800000,
              endMs: 3600000,
            ),
          ],
        ),
      );
      await addThroughCard(rig, book.id);
      final port = rig.container.read(chapterMatchReviewPortProvider);
      final loaded = await port.load(book.id);
      expect(loaded.snapshot!.summary.text, '2 of 2 audio chapters matched');
      final header = await port.header(book.id);
      expect(header.bookTitle, wiringEpubTitle);

      final edit = await port.setNoMatch(book.id, 0);
      expect(edit.snapshot.summary.text, '1 of 2 audio chapters matched');
      expect(edit.snapshot.rows[0].manual, isTrue);

      final set = await port.setTextChapter(book.id, 1, 0);
      expect(set.snapshot.rows[1].text, 0);
      expect(set.snapshot.rows[1].manual, isTrue);

      await expectLater(
        port.setTextChapter(book.id, 0, 0),
        throwsA(
          isA<MatchEditException>().having(
            (e) => e.problem,
            'problem',
            MatchEditProblem.textChapterTaken,
          ),
        ),
      );
      final stored = (await port.load(book.id)).snapshot!;
      expect(stored.rows[0].text, isNull);

      final undone = await port.undo(book.id, set.undo);
      expect(undone.rows, edit.snapshot.rows);
      await port.setTextChapter(book.id, 1, 0);

      final reset = await port.reset(book.id);
      expect(reset.snapshot!.rows.where((r) => r.manual), isEmpty);
      expect(reset.snapshot!.summary.text, '2 of 2 audio chapters matched');
    });
  });
}
