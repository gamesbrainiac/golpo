// Accessibility pass for the chapter matching UI (task 3.13 of
// add-companion-texts): the card's summary and "Review chapter matches"
// action, the review screen and its picker, the Reset dialog, and the Text
// tab's follow chrome (indicator, notes, "Listen from this chapter",
// contents sheet). Each row or control is read as one sentence in order,
// announcements are polite, exact and once, targets are 44 pt (the follow
// indicator and the Listen strip 48 pt), 200% text on
// a 320 pt phone and a tablet does not clip, focus lands where the user was,
// keyboard operates everything, and contrast holds in both themes.
// Goldens at 200%: regenerate from `app/` with
//   fvm flutter test --update-goldens test/features/companion_text/match_a11y_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chapter_review_port.dart';
import '../../support/follow_harness.dart';
import '../../support/match_review_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];

/// Text titles "Chapter n", audio titles "Chapter n": the spec's example.
FakeReviewPort _port({
  int audio = 24,
  Set<int> uncertain = const {},
  Set<int> manual = const {},
  Set<int> none = const {},
  List<String>? audioTitles,
}) => FakeReviewPort(
  rows: reviewRows(audio, uncertain: uncertain, manual: manual, none: none),
  meta: reviewMeta(
    audioTitles: audioTitles ?? numberedTitles(audio),
    textTitles: numberedTitles(audio),
  ),
);

Finder get _listScrollable => find.descendant(
  of: find.byKey(chapterMatchesListKey),
  matching: find.byType(Scrollable),
);

Finder _row(int number) => find.byKey(chapterMatchRowKey(number - 1));

Future<void> _openPicker(WidgetTester tester, int number) async {
  await tester.scrollUntilVisible(
    _row(number),
    200,
    scrollable: _listScrollable,
  );
  await tester.ensureVisible(_row(number));
  await tester.pump();
  await tester.tap(_row(number));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, Finder entry) async {
  await tester.ensureVisible(entry);
  await tester.pump();
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

SemanticsData _data(WidgetTester tester, Finder f) =>
    tester.getSemantics(f).getSemanticsData();

/// Every semantics node of the tree, in traversal order.
List<SemanticsNode> _nodes(WidgetTester tester) {
  final out = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    out.add(n);
    for (final c in n.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      walk(c);
    }
  }

  walk(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

void main() {
  setUpAll(loadGolpoFonts);

  group('review rows read as one sentence', () {
    testWidgets('matched, to check, changed by you, not matched', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final port = _port(
        audio: 8,
        uncertain: {2},
        manual: {3, 5},
        none: {5},
        audioTitles: [
          'Intro',
          'One',
          'The Garden',
          'Four',
          'Five',
          'Six',
          'Seven',
          'Eight',
        ],
      );
      await pumpReview(tester, port);
      final cases = {
        1: 'Audio chapter 1, Intro, matched to text chapter, Chapter 1',
        3:
            'Audio chapter 3, The Garden, matched to text chapter, Chapter 3, '
            'to check',
        4:
            'Audio chapter 4, Four, matched to text chapter, Chapter 4, '
            'changed by you',
        6: 'Audio chapter 6, Six, not matched, changed by you',
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        final d = _data(tester, _row(key));
        expect(d.label, value);
        expect(d.hint, 'Change match');
        expect(d.flagsCollection.isButton, isTrue);
      }
      // The rows' children are hidden: no node reads a row's title twice.
      final reads = [
        for (final n in _nodes(tester))
          if (n.getSemanticsData().label.contains('The Garden')) n,
      ];
      expect(reads, hasLength(1));
      handle.dispose();
    });

    testWidgets('the row being saved says so and is disabled', (tester) async {
      final handle = tester.ensureSemantics();
      final port = _port(audio: 4)..hold = Completer<void>();
      await pumpReview(tester, port);
      await _openPicker(tester, 2);
      await tester.tap(find.byKey(chapterPickerNoMatchKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final d = _data(tester, _row(2));
      expect(
        d.label,
        'Audio chapter 2, Chapter 2, matched to text chapter, Chapter 2, '
        'Saving',
      );
      expect(d.flagsCollection.isEnabled.name, 'isFalse');
      port.hold!.complete();
      await tester.pumpAndSettle();
      handle.dispose();
    });

    testWidgets('the summary is one node with the whole sentence, a header '
        'comes first', (tester) async {
      final handle = tester.ensureSemantics();
      final port = _port(
        audio: 24,
        uncertain: {1, 3, 5},
        none: {20, 21, 22, 23},
      );
      await pumpReview(tester, port);
      final summary = _data(tester, find.byKey(chapterMatchesSummaryKey));
      expect(
        summary.label,
        contains('20 of 24 audio chapters matched, 3 to check'),
      );
      final headers = [
        for (final n in _nodes(tester))
          if (n.getSemanticsData().flagsCollection.isHeader)
            n.getSemanticsData().label,
      ];
      expect(headers, contains(contains('The Test Book')));
      handle.dispose();
    });

    testWidgets('Reset to automatic reads its reason when disabled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpReview(tester, _port(audio: 4));
      final d = _data(tester, find.byKey(chapterMatchesResetKey));
      expect(
        d.label,
        'Reset to automatic, Nothing to reset: you have not changed any match.',
      );
      expect(d.flagsCollection.isEnabled.name, 'isFalse');
      handle.dispose();
    });
  });

  group('picker', () {
    testWidgets('entries read position, title and note; header names the row', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpReview(tester, _port(audio: 8, manual: {3}));
      await _openPicker(tester, 6);
      expect(
        _data(tester, find.byKey(chapterPickerEntryKey(5))).label,
        'Chapter 6 of 8, Chapter 6, Current match',
      );
      expect(
        _data(tester, find.byKey(chapterPickerEntryKey(3))).label,
        'Chapter 4 of 8, Chapter 4, Set by you for audio chapter 4',
      );
      expect(
        _data(tester, find.byKey(chapterPickerEntryKey(0))).label,
        'Chapter 1 of 8, Chapter 1, Matched to audio chapter 1',
      );
      expect(
        _data(tester, find.byKey(chapterPickerNoMatchKey)).label,
        'No match',
      );
      final headers = [
        for (final n in _nodes(tester))
          if (n.getSemanticsData().flagsCollection.isHeader)
            n.getSemanticsData().label,
      ];
      expect(headers, contains('Choose the text chapter for audio chapter 6'));
      handle.dispose();
    });

    testWidgets('keyboard: tab to a row, enter opens, enter picks; focus '
        'returns to the edited row', (tester) async {
      final port = _port(audio: 8);
      await pumpReview(tester, port);
      // Tab until a row is focused.
      FocusNode? focus() => FocusManager.instance.primaryFocus;
      Key? rowKeyOfFocus() {
        final ctx = focus()?.context;
        if (ctx == null) return null;
        Key? found;
        ctx.visitAncestorElements((e) {
          final k = e.widget.key;
          if (k is ValueKey<String> &&
              k.value.startsWith('chapter-match-row:')) {
            found = k;
            return false;
          }
          return true;
        });
        return found;
      }

      for (var i = 0; i < 6 && rowKeyOfFocus() == null; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(rowKeyOfFocus(), chapterMatchRowKey(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(rowKeyOfFocus(), chapterMatchRowKey(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(chapterPickerKey), findsOneWidget);
      // Arrow/tab inside the picker reaches an entry; enter chooses it.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(chapterPickerKey), findsNothing);
      expect(
        port.calls.where((c) => c.startsWith('set:') || c.startsWith('none:')),
        hasLength(1),
      );
      expect(
        rowKeyOfFocus(),
        chapterMatchRowKey(2),
        reason: 'focus returns to the edited row',
      );
    });
  });

  group('announcements', () {
    testWidgets('a change: one sentence with the new summary', (tester) async {
      final port = _port(audio: 8);
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 5);
      await _choose(tester, find.byKey(chapterPickerEntryKey(5)));
      expect(rig.said, [
        'Audio chapter 5 matched to Chapter 6. 2 later chapters moved too. '
            '1 other chapter now has no match. 7 of 8 audio chapters matched. '
            'To take it back, use Undo at the bottom of the screen',
      ]);
    });

    testWidgets('No match', (tester) async {
      final rig = await pumpReview(tester, _port(audio: 8));
      await _openPicker(tester, 2);
      await _choose(tester, find.byKey(chapterPickerNoMatchKey));
      expect(rig.said, [
        'Audio chapter 2 set to no match. 7 of 8 audio chapters matched. '
            'To take it back, use Undo at the bottom of the screen',
      ]);
    });

    testWidgets('the taken-chapter refusal once, with its snack bar silent', (
      tester,
    ) async {
      final port = _port(audio: 8, manual: {2});
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 7);
      await _choose(tester, find.byKey(chapterPickerEntryKey(2)));
      expect(rig.said, [ChapterReviewText.taken(3)]);
    });

    testWidgets('a failed save once', (tester) async {
      final port = _port(audio: 8)..editError = StateError('disk');
      final rig = await pumpReview(tester, port);
      await _openPicker(tester, 2);
      await _choose(tester, find.byKey(chapterPickerNoMatchKey));
      expect(rig.said, [ChapterReviewText.saveFailed]);
    });

    testWidgets('reset: the result with the new summary, once', (tester) async {
      final port = _port(audio: 8, manual: {1});
      final rig = await pumpReview(tester, port);
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
      await tester.pumpAndSettle();
      expect(rig.said, [
        'Matches reset to automatic. 8 of 8 audio chapters matched',
      ]);
    });

    testWidgets('cancelling the reset says nothing', (tester) async {
      final rig = await pumpReview(tester, _port(audio: 8, manual: {1}));
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetCancelKey));
      await tester.pumpAndSettle();
      expect(rig.said, isEmpty);
    });
  });

  group('focus after reset', () {
    testWidgets('moves to the summary', (tester) async {
      final port = _port(audio: 8, manual: {1});
      await pumpReview(tester, port);
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'chapter-matches-summary',
      );
    });
  });

  group('targets and contrast', () {
    for (final (theme, dark) in _themes) {
      testWidgets('44 pt everywhere on screen, picker and dialog; contrast, '
          '$theme', (tester) async {
        final handle = tester.ensureSemantics();
        final port = _port(audio: 8, uncertain: {2}, manual: {3}, none: {5});
        await pumpReview(
          tester,
          port,
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        for (final n in [1, 2, 3, 4]) {
          final size = tester.getSize(_row(n));
          expect(size.height, greaterThanOrEqualTo(44));
        }
        // Icons of the markers: 3:1 against the row.
        final scheme = Theme.of(tester.element(_row(3))).colorScheme;
        final rowColor = Color.alphaBlend(
          scheme.tertiaryContainer.withValues(alpha: 0.5),
          Theme.of(tester.element(_row(3))).scaffoldBackgroundColor,
        );
        expect(
          contrastRatio(scheme.onSurface, rowColor),
          greaterThanOrEqualTo(4.5),
        );
        await _openPicker(tester, 3);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(
          tester.getSize(find.byKey(chapterPickerEntryKey(2))).height,
          greaterThanOrEqualTo(44),
        );
        await tester.tap(find.byKey(chapterPickerEntryKey(2)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(chapterMatchesResetKey));
        await tester.pumpAndSettle();
        for (final k in [
          chapterMatchesResetCancelKey,
          chapterMatchesResetConfirmKey,
        ]) {
          final s = tester.getSize(find.byKey(k));
          expect(s.height, greaterThanOrEqualTo(44));
          expect(s.width, greaterThanOrEqualTo(44));
        }
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  group('text scale', () {
    for (final (name, size) in [
      ('320 pt phone', const Size(320, 640)),
      ('tablet', const Size(800, 1280)),
    ]) {
      testWidgets('screen, picker and dialog fit at 200% on a $name', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final port = _port(
          audio: 12,
          uncertain: {2},
          manual: {3},
          audioTitles: [
            for (var i = 1; i <= 12; i++)
              'An extraordinarily long audio chapter title number $i',
          ],
        );
        await pumpReview(tester, port, textScale: 2, size: size);
        expect(tester.takeException(), isNull);
        await _openPicker(tester, 4);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(chapterPickerEntryKey(3)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(chapterMatchesResetKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }
  });

  group('the card', () {
    testWidgets('summary and action read as sentences', (tester) async {
      final handle = tester.ensureSemantics();
      final port = _port(
        audio: 24,
        uncertain: {1, 3, 5},
        none: {20, 21, 22, 23},
      );
      await pumpReview(tester, port, openScreen: false);
      expect(
        find.bySemanticsLabel(
          'Test Book, Project Gutenberg, 1.1 MB, 20 of 24 audio chapters matched, 3 to check',
        ),
        findsOneWidget,
      );
      expect(
        _data(tester, find.byKey(companionReviewKey)).label,
        'Review chapter matches, 3 to check',
      );
      expect(
        tester.getSize(find.byKey(companionReviewKey)).height,
        greaterThanOrEqualTo(44),
      );
      handle.dispose();
    });

    for (final (theme, dark) in _themes) {
      testWidgets('golden: linked card with summary at 200%, $theme', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final port = _port(
          audio: 24,
          uncertain: {1, 3, 5},
          none: {20, 21, 22, 23},
        );
        await pumpReview(
          tester,
          port,
          openScreen: false,
          dark: dark,
          textScale: 2,
          size: const Size(320, 700),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/a11y_card_linked_$theme.png'),
        );
        handle.dispose();
      }, tags: ['golden']);
    }
  });

  group('the Text tab chrome', () {
    final matches = <int?>[0, 1, 2, null, 4, 5];

    testWidgets('indicator: toggle states read in words', (tester) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: matches, audio: 1);
      await f.pump(tester);
      await f.settle(tester);
      var d = _data(tester, find.byKey(followIndicatorKey));
      expect(d.label, 'Following the audio chapter, on');
      expect(d.flagsCollection.isToggled.name, 'isTrue');
      expect(d.flagsCollection.isButton, isTrue);
      await f.userDrag(tester);
      d = _data(tester, find.byKey(followIndicatorKey));
      expect(d.label, 'Estimated position, off');
      expect(d.flagsCollection.isToggled.name, 'isFalse');
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      f.audio(3);
      await f.settle(tester);
      d = _data(tester, find.byKey(followIndicatorKey));
      expect(d.label, 'No matching text for this audio chapter');
      expect(d.flagsCollection.isEnabled.name, 'isFalse');
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(passingMessageKey),
                matching: find.byType(Text),
              ),
            )
            .data,
        'No matching text for this chapter',
      );
      expect(f.rig.said, contains('No matching text for this chapter'));
      handle.dispose();
    });

    testWidgets('Listen from this chapter and its note read as sentences', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: [0, 1, 2, 3, null, 5], audio: 1);
      await f.pump(tester);
      await f.settle(tester);
      await f.readChapter(tester, 5);
      final d = _data(tester, find.byKey(listenFromChapterKey));
      expect(d.label, 'Listen from this chapter, Chapter 6, Title 5');
      expect(d.flagsCollection.isButton, isTrue);
      expect(
        tester.getSize(find.byKey(listenFromChapterKey)).height,
        greaterThanOrEqualTo(44),
      );
      // Title, indicator, then the action: the visual order.
      final order = [
        for (final n in _nodes(tester)) n.getSemanticsData().label,
      ];
      final at = [
        order.indexWhere((l) => l == 'Title 5'),
        order.indexWhere((l) => l.startsWith('Estimated position')),
        order.indexWhere((l) => l.startsWith('Listen from this chapter')),
      ];
      expect(at, everyElement(isNonNegative));
      expect(at, orderedEquals([...at]..sort()));
      await f.readChapter(tester, 4);
      expect(
        _data(tester, find.byKey(noAudioNoteKey)).label,
        'No matching audio chapter',
      );
      expect(find.byKey(listenFromChapterKey), findsNothing);
      handle.dispose();
    });

    group('announcements', () {
      testWidgets('audio chapters while following: once per chapter, '
          'coalesced while scrubbing', (tester) async {
        final f = FollowRig(matches: matches);
        await f.pump(tester);
        await f.settle(tester);
        f.audio(1);
        await f.settle(tester);
        for (final c in [2, 4, 5]) {
          f.audio(c);
          await tester.pump(const Duration(milliseconds: 60));
        }
        await f.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(f.rig.said, ['Chapter 2, Title 1', 'Chapter 6, Title 5']);
      });

      testWidgets('the user turning following off by scrolling: once, not on '
          'every scroll', (tester) async {
        final f = FollowRig(matches: matches);
        await f.pump(tester);
        await f.settle(tester);
        await f.userDrag(tester);
        await f.userDrag(tester);
        await f.userDrag(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(f.rig.said.where((m) => m.contains('Estimated position')), [
          'Estimated position, off',
        ]);
      });

      testWidgets('the user tapping the indicator: the toggle reads itself, '
          'no extra off', (tester) async {
        final f = FollowRig(matches: matches, audio: 2);
        await f.pump(tester);
        await f.settle(tester);
        await f.readChapter(tester, 5);
        await tester.pump(const Duration(seconds: 3));
        f.rig.said.clear();
        await tester.tap(find.byKey(followIndicatorKey));
        await f.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(f.rig.said.where((m) => m.contains('off')), isEmpty);
        expect(f.rig.said, ['Chapter 3, Title 2']);
      });

      testWidgets('Listen from this chapter: the chapter once, not twice', (
        tester,
      ) async {
        final f = FollowRig(matches: matches, audio: 1);
        await f.pump(tester);
        await f.settle(tester);
        await f.readChapter(tester, 5);
        f.rig.said.clear();
        await tester.tap(find.byKey(listenFromChapterKey));
        await f.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(f.rig.said, ['Chapter 6 of 6, Audio 5']);
      });

      testWidgets('nothing is said while the Text tab is hidden', (
        tester,
      ) async {
        final f = FollowRig(matches: matches);
        await f.pump(tester);
        await f.settle(tester);
        f.shownNotifier.value = false;
        await f.settle(tester);
        f.audio(2);
        await f.settle(tester);
        f.audio(4);
        await f.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(f.rig.said, isEmpty);
      });
    });

    group('200% text', () {
      for (final (name, size) in [
        ('square 320 pt slot', const Size(320, 320)),
        ('320 pt phone', const Size(320, 640)),
        ('tablet', const Size(800, 1280)),
      ]) {
        testWidgets('every strip fits and scrolls on a $name', (tester) async {
          final handle = tester.ensureSemantics();
          final f = FollowRig(
            size: size,
            textScale: 2,
            matches: [0, 1, 2, 3, null, 5],
            audio: 1,
          );
          await f.pump(tester);
          await f.settle(tester);
          await f.readChapter(tester, 5);
          expect(tester.takeException(), isNull);
          // The Listen strip is reachable by the keyboard: tabbing to it
          // scrolls it into the chrome's window.
          var reached = false;
          for (var i = 0; i < 8 && !reached; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            final ctx = FocusManager.instance.primaryFocus?.context;
            reached =
                ctx != null &&
                find
                    .descendant(
                      of: find.byKey(listenFromChapterKey),
                      matching: find.byWidget(ctx.widget),
                    )
                    .evaluate()
                    .isNotEmpty;
          }
          expect(reached, isTrue, reason: 'tab reaches Listen');
          await tester.pump(const Duration(milliseconds: 300));
          final rect = tester.getRect(find.byKey(listenFromChapterKey));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
          expect(rect.height, greaterThanOrEqualTo(48));
          // And by a screen reader: the node offers a tap and is not hidden.
          final d = _data(tester, find.byKey(listenFromChapterKey));
          expect(d.hasAction(SemanticsAction.tap), isTrue);
          expect(d.flagsCollection.isHidden, isFalse);
          // The indicator, scrolled back, still is 48 pt and a tap target.
          await tester.ensureVisible(find.byKey(followIndicatorKey));
          await tester.pump();
          expect(
            tester.getSize(find.byKey(followIndicatorKey)).height,
            greaterThanOrEqualTo(48),
          );
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          handle.dispose();
        });
      }
    });

    for (final (theme, dark) in _themes) {
      testWidgets('contrast: text 4.5:1, icons 3:1, $theme', (tester) async {
        final f = FollowRig(
          dark: dark,
          matches: [0, 1, 2, 3, null, 5],
          audio: 1,
        );
        await f.pump(tester);
        await f.settle(tester);
        await f.readChapter(tester, 5);
        final scheme = Theme.of(tester.element(find.byKey(followIndicatorKey)))
            .colorScheme;
        final page = Theme.of(tester.element(find.byKey(followIndicatorKey)))
            .scaffoldBackgroundColor;
        // Indicator: label and icon in onSurface; Listen in primary.
        expect(
          contrastRatio(scheme.onSurface, page),
          greaterThanOrEqualTo(4.5),
        );
        expect(contrastRatio(scheme.primary, page), greaterThanOrEqualTo(4.5));
        // Disabled indicator and notes: onSurfaceVariant on their ground.
        expect(
          contrastRatio(scheme.onSurfaceVariant, page),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(
            scheme.onSurfaceVariant,
            scheme.surfaceContainerHighest,
          ),
          greaterThanOrEqualTo(4.5),
        );
        final handle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      });

      for (final state in ['following', 'off', 'unmatched', 'listen']) {
        testWidgets('golden: $state at 200%, $theme', (tester) async {
          final f = FollowRig(
            dark: dark,
            size: const Size(320, 480),
            textScale: 2,
            matches: [0, 1, 2, null, 4, 5],
            audio: state == 'listen' ? 1 : 0,
          );
          await f.pump(tester);
          await f.settle(tester);
          switch (state) {
            case 'off':
              await f.userDrag(tester);
            case 'unmatched':
              f.audio(3);
              await f.settle(tester);
            case 'listen':
              await f.readChapter(tester, 5);
          }
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/a11y_chrome_${state}_$theme.png'),
          );
        }, tags: ['golden']);
      }
    }
  });

  group('the contents sheet', () {
    for (final (name, size) in [
      ('square 320 pt slot', const Size(320, 320)),
      ('tablet', const Size(800, 1280)),
    ]) {
      testWidgets('does not overflow at 200% in a $name', (tester) async {
        final handle = tester.ensureSemantics();
        final f = FollowRig(size: size, textScale: 2);
        await f.pump(tester);
        await f.settle(tester);
        await tester.tap(find.byKey(readerContentsButtonKey));
        await f.settle(tester);
        expect(find.byKey(readerContentsListKey), findsOneWidget);
        expect(tester.takeException(), isNull);
        final row = tester.getSemantics(find.byKey(readerContentsRowKey(0)));
        expect(
          row.getSemanticsData().label,
          startsWith('Chapter 1 of 6, Title 0'),
        );
        expect(
          tester.getSize(find.byKey(readerContentsRowKey(0))).height,
          greaterThanOrEqualTo(44),
        );
        handle.dispose();
      });
    }
  });
}
