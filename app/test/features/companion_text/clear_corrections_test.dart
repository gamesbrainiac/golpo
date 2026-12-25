// "Clear corrections" for one chapter and for the whole book, and the
// whole-book estimate switch of the Companion text card (add-companion-texts
// task 3.23): the actions sit on the paragraph sheet, ask first naming how
// many corrections go and for what, announce the outcome, and leave
// everything but the stored points alone. Checked on a phone, at 200% text
// on a narrow phone and on a landscape tablet.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/auto_scroll_harness.dart';
import '../../support/clear_corrections_harness.dart';
import '../../support/paragraph_actions_harness.dart';

void _test(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, body, timeout: const Timeout(Duration(seconds: 40)));

Finder _reason(String text) => find.descendant(
  of: find.byType(ParagraphActionsSheet),
  matching: find.text(text),
);

void main() {
  group('the actions on the paragraph sheet', () {
    _test('are off, with a reason, when there is nothing to clear', (
      tester,
    ) async {
      final f = await openClearRig(tester);
      await tapParagraph(tester, f, 1, 5);
      for (final key in clearKeys) {
        expect(tester.widget<ListTile>(find.byKey(key)).enabled, isFalse);
      }
      expect(_reason(clearChapterNone), findsOneWidget);
      expect(_reason(clearBookNone), findsOneWidget);
      await tester.tap(find.byKey(readerClearBookKey));
      await settleWithDb(tester, f);
      expect(find.byKey(companionClearDialogKey), findsNothing);
    });

    _test('this chapter is off when only another chapter has points', (
      tester,
    ) async {
      final f = await openClearRig(tester);
      await seedPoint(tester, f, audio: 2, audioMs: 1000, block: 2, word: 3);
      await settleWithDb(tester, f);
      await tapParagraph(tester, f, 1, 5);
      expect(
        tester.widget<ListTile>(find.byKey(readerClearChapterKey)).enabled,
        isFalse,
      );
      expect(
        tester.widget<ListTile>(find.byKey(readerClearBookKey)).enabled,
        isTrue,
      );
    });

    _test('a whole-book audiobook offers only the book action', (tester) async {
      final f = await openClearRig(tester, wholeBook: true);
      await seedPoint(tester, f, audio: 0, audioMs: 1000, block: 2, word: 3);
      await settleWithDb(tester, f);
      await f.readChapter(tester, 0);
      await tapParagraph(tester, f, 0, 1);
      expect(find.byKey(readerClearChapterKey), findsNothing);
      expect(
        tester.widget<ListTile>(find.byKey(readerClearBookKey)).enabled,
        isTrue,
      );
    });
  });

  group('Clear corrections for this chapter', () {
    _test('asks with the count first, Cancel is focused and changes '
        'nothing', (tester) async {
      final f = await openClearRig(tester);
      await seedThreePoints(tester, f);
      await tapParagraph(tester, f, 1, 5);
      await chooseAction(tester, f, readerClearChapterKey);
      expect(find.byKey(companionClearDialogKey), findsOneWidget);
      expect(
        find.text('This removes 2 corrections for this chapter.'),
        findsOneWidget,
      );
      final focus = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<TextButton>();
      expect(focus?.key, companionClearCancelKey);
      for (final key in [companionClearCancelKey, companionClearConfirmKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
      }
      await tester.tap(find.byKey(companionClearCancelKey));
      await settleWithDb(tester, f);
      expect(await storedPoints(tester, f, 1), hasLength(2));
      expect(await storedPoints(tester, f, 2), hasLength(1));
      expect(f.rig.said, isNot(contains(clearedChapter)));
    });

    _test('removes only that chapter, announces it and the marker falls '
        'back to the proportion at once', (tester) async {
      final f = await openClearRig(tester);
      await seedThreePoints(tester, f);
      expect(f.markerBlock(tester), f.global(1, 6));
      final before = f.audioChapter;
      final position = f.positionMs;
      await tapParagraph(tester, f, 1, 5);
      await chooseAction(tester, f, readerClearChapterKey);
      await chooseAction(tester, f, companionClearConfirmKey);
      expect(await storedPoints(tester, f, 1), isEmpty);
      expect(await storedPoints(tester, f, 2), hasLength(1));
      expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
      expect(f.rig.said, contains(clearedChapter));
      expect(find.text(clearedChapter), findsOneWidget);
      // Nothing else moved: no seek, same audio chapter and position.
      expect(f.paragraphPort.seeks, isEmpty);
      expect(f.audioChapter, before);
      expect(f.positionMs, position);
      expect(
        f.container
            .read(textFollowControllerProvider('book-1'))
            .state
            .following,
        isTrue,
      );
    });

    _test('one correction is said in the singular', (tester) async {
      final f = await openClearRig(tester);
      await seedPoint(tester, f, audio: 1, audioMs: 1000, block: 2, word: 3);
      await settleWithDb(tester, f);
      await tapParagraph(tester, f, 1, 5);
      await chooseAction(tester, f, readerClearChapterKey);
      expect(
        find.text('This removes 1 correction for this chapter.'),
        findsOneWidget,
      );
    });
  });

  group('Clear corrections for the whole book', () {
    _test('asks with the total, then removes every chapter', (tester) async {
      final f = await openClearRig(tester);
      await seedThreePoints(tester, f);
      await tapParagraph(tester, f, 1, 5);
      await chooseAction(tester, f, readerClearBookKey);
      expect(
        find.text('This removes 3 corrections for the whole book.'),
        findsOneWidget,
      );
      await chooseAction(tester, f, companionClearConfirmKey);
      expect(await storedPoints(tester, f, 1), isEmpty);
      expect(await storedPoints(tester, f, 2), isEmpty);
      expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
      expect(f.rig.said, contains(clearedBook));
      expect(f.paragraphPort.seeks, isEmpty);
    });

    _test('Cancel keeps every point', (tester) async {
      final f = await openClearRig(tester);
      await seedThreePoints(tester, f);
      await tapParagraph(tester, f, 1, 5);
      await chooseAction(tester, f, readerClearBookKey);
      await chooseAction(tester, f, companionClearCancelKey);
      expect(await storedPoints(tester, f, 1), hasLength(2));
      expect(await storedPoints(tester, f, 2), hasLength(1));
    });

    _test('in a whole-book audiobook the points of chapter 0 go and '
        'the switch stays on', (tester) async {
      final f = await openClearRig(
        tester,
        wholeBook: true,
        durationMs: 240 * minuteMs,
      );
      await seedPoint(tester, f, audio: 0, audioMs: 1000, block: 2, word: 3);
      await settleWithDb(tester, f);
      await f.readChapter(tester, 0);
      await tapParagraph(tester, f, 0, 1);
      await chooseAction(tester, f, readerClearBookKey);
      await chooseAction(tester, f, companionClearConfirmKey);
      expect(await storedPoints(tester, f, 0), isEmpty);
      expect(
        await driven<bool>(
          tester,
          () => WholeBookEstimateStore(f.db!).isOn('book-1'),
        ),
        isTrue,
      );
    });
  });

  group('accessibility and layouts', () {
    for (final (name, size, scale) in [
      ('a narrow phone at 200% text', const Size(320, 640), 2.0),
      ('a landscape tablet', const Size(1024, 768), 1.0),
    ]) {
      _test('$name: targets, no overflow, the dialog stacks', (tester) async {
        final f = await openClearRig(tester, size: size, textScale: scale);
        await seedThreePoints(tester, f);
        await tapParagraph(tester, f, 1, 5);
        for (final key in clearKeys) {
          await tester.ensureVisible(find.byKey(key));
          expect(
            tester.getSize(find.byKey(key)).height,
            greaterThanOrEqualTo(48),
          );
        }
        await chooseAction(tester, f, readerClearChapterKey);
        expect(find.byKey(companionClearDialogKey), findsOneWidget);
        for (final key in [companionClearCancelKey, companionClearConfirmKey]) {
          await tester.ensureVisible(find.byKey(key));
          expect(
            tester.getSize(find.byKey(key)).height,
            greaterThanOrEqualTo(48),
          );
        }
        expect(tester.takeException(), isNull);
        final handle = tester.ensureSemantics();
        expect(
          tester.getSemantics(find.byKey(companionClearConfirmKey)),
          matchesSemantics(
            label: 'Clear corrections',
            isButton: true,
            hasTapAction: true,
            isEnabled: true,
            hasEnabledState: true,
            isFocusable: true,
            hasFocusAction: true,
          ),
        );
        handle.dispose();
      });
    }
  });

  group('the no-chapters card message and the whole-book switch', () {
    _test('a one-file audiobook shows the message and the switch, off', (
      tester,
    ) async {
      final sets = <(String, bool)>[];
      await pumpNoChaptersCard(tester, noChapters: true, sets: sets);
      expect(find.text(CompanionCardText.noChapters), findsOneWidget);
      expect(find.text(CompanionCardText.wholeBookSwitch), findsOneWidget);
      final tile = tester.widget<SwitchListTile>(
        find.byKey(companionWholeBookKey),
      );
      expect(tile.value, isFalse);
      expect(
        tester.getSize(find.byKey(companionWholeBookKey)).height,
        greaterThanOrEqualTo(48),
      );
    });

    _test('turning it on and off is stored and announced', (tester) async {
      final sets = <(String, bool)>[];
      await pumpNoChaptersCard(tester, noChapters: true, sets: sets);
      await tester.tap(find.byKey(companionWholeBookKey));
      await tester.pump();
      await tester.pump();
      expect(sets, [('b1', true)]);
      expect(
        tester.widget<SwitchListTile>(find.byKey(companionWholeBookKey)).value,
        isTrue,
      );
      await tester.tap(find.byKey(companionWholeBookKey));
      await tester.pump();
      expect(sets, [('b1', true), ('b1', false)]);
    });

    _test('a book with chapters shows no switch', (tester) async {
      await pumpNoChaptersCard(tester, noChapters: false, sets: []);
      expect(find.byKey(companionWholeBookKey), findsNothing);
    });

    _test('at 200% text on a narrow phone it wraps without overflow', (
      tester,
    ) async {
      await pumpNoChaptersCard(
        tester,
        noChapters: true,
        sets: [],
        textScale: 2,
        size: const Size(320, 640),
      );
      await tester.ensureVisible(find.byKey(companionWholeBookKey));
      expect(tester.takeException(), isNull);
      expect(find.text(CompanionCardText.wholeBookSwitch), findsOneWidget);
    });
  });
}
