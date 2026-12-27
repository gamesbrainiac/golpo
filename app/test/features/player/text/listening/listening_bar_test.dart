// "Find my place" in the Text tab (locate-by-listening tasks 6.2 and 6.3).
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/auto_scroll_harness.dart';
import '../../../../support/fake_chapter_review_port.dart';
import '../../../../support/listening_tab_harness.dart';
import '../../../../support/real_font_harness.dart';

void main() {
  setUpAll(useRealFonts);

  int global(int audio, int block) => listeningTab.follow.global(audio, block);

  testWidgets('off: no bar, nothing asked; switched on and off while open', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: false);
    await tab.pause(tester);
    expect(find.byKey(listeningBarKey), findsNothing);
    expect(tab.recogniser.requests, isEmpty);
    tab.setOn(true);
    await tab.settle(tester);
    expect(find.text(findMyPlaceLabel), findsOneWidget);
    tab.setOn(false);
    await tab.settle(tester);
    expect(find.byKey(listeningBarKey), findsNothing);
  });

  testWidgets('a pause moves the marker and the text, says so once, Undo', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    expect(tab.markerAt, global(1, estimatedBlock));
    expect(find.byKey(listeningMessageKey), findsNothing);
    tab.follow.rig.said.clear();
    await tab.pause(tester);
    expect(tab.recogniser.requests, hasLength(1));
    expect(tab.seen, [placeFoundLabel]);
    expect(tab.follow.rig.said, [placeFoundLabel]);
    expect(tab.markerAt, global(1, narratedBlock));
    expect(tab.follow.controller.location, isNot(tab.follow.marked));
    await tab.tap(tester, placeUndoKey);
    expect(tab.markerAt, global(1, estimatedBlock));
    expect(await tab.heard(tester, 1), isEmpty);
    expect(tab.follow.rig.said, [placeFoundLabel, placeUndone]);
    expect(find.byKey(listeningMessageKey), findsNothing);
  });

  testWidgets('a place found, or taken back, right after a scroll is shown', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    final follow = tab.follow;
    // The audio goes on out of view and is paused there: the text scrolls.
    const steps = 6;
    tab.recogniser.answer = null;
    follow
      ..seekTo(listeningPositionMs + steps * 16000)
      ..setPlaying(false);
    // The answer comes when the sampling has stopped and the next scroll has
    // to wait, because the last one was less than 2 seconds ago.
    await tab.let(tester, const Duration(milliseconds: 2000));
    expect(follow.markerBlock(tester), global(1, estimatedBlock + steps));
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.settle(tester);
    expect(tab.message(tester), placeFoundLabel);
    expect(tab.markerAt, global(1, narratedBlock + steps));
    expect(follow.markerBlock(tester), tab.markerAt, reason: 'in view');

    // Taken back at once, while the text has only just moved.
    await tester.tap(find.byKey(placeUndoKey));
    await tab.settle(tester);
    await tab.settle(tester);
    expect(tab.markerAt, global(1, estimatedBlock + steps));
    expect(follow.markerBlock(tester), tab.markerAt, reason: 'in view');
  });

  testWidgets('"Find my place" turns following on and lands there once', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    await tab.follow.userDrag(tester);
    await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
    await tab.settle(tester);
    expect(tab.following, isFalse);
    tab.follow.rig.said.clear();
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.following, isTrue);
    expect(tab.follow.controller.location!.chapterIndex, 1);
    expect(tab.markerAt, global(1, narratedBlock));
    expect(
      tab.follow.rig.said.where((s) => s == placeFoundLabel),
      hasLength(1),
    );
  });

  testWidgets('the text stays with a listener who scrolls meanwhile', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.answer = null;
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.message(tester), listeningNowLabel);
    await tab.follow.userDrag(tester);
    final at = tab.follow.controller.location;
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.settle(tester);
    expect(tab.message(tester), placeFoundLabel);
    expect(tab.following, isFalse);
    expect(tab.follow.controller.location, at);
  });

  testWidgets('a second tap while it listens starts nothing', (tester) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.answer = null;
    await tab.tap(tester, findMyPlaceKey);
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.recogniser.requests, hasLength(1));
    expect(tab.recogniser.cancelled, 0);
    expect(
      tester.getSemantics(find.byKey(findMyPlaceKey)).value,
      listeningNowLabel,
    );
    tab.recogniser.complete(const SpeechWindowWords([]));
    await tab.settle(tester);
    expect(tab.follow.rig.said, contains(placeNotSureLabel));
  });

  testWidgets('a file with an uncertain clock: silent on pause, then one '
      'plain line without a second try', (tester) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.unreliableFiles.add('/books/0.mp3');
    tab.follow.rig.said.clear();
    await tab.pause(tester);
    expect(tab.seen, isEmpty);
    expect(tab.follow.rig.said, isEmpty);
    await tab.tap(tester, findMyPlaceKey);
    final line = listeningProblemText(ListeningProblem.fileUnsuitable);
    expect(tab.message(tester), line);
    expect(line, isNot(contains('again')));
    expect(tab.recogniser.requests, hasLength(1));
  });

  testWidgets('language data of the text: asked for, loaded after a yes, then '
      'the place is found', (tester) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    await tab.pause(tester);
    expect(tab.seen, isEmpty, reason: 'silent on pause');
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    expect(tab.recogniser.prepared, isEmpty);
    await tab.tap(tester, languageDataNoKey);
    expect(tab.recogniser.prepared, isEmpty);
    expect(find.byKey(languageDataYesKey), findsNothing);
    await tab.tap(tester, findMyPlaceKey);
    await tab.tap(tester, languageDataYesKey);
    expect(tab.recogniser.prepared, ['en']);
    expect(tab.recogniser.lastLanguagesInUse, contains('en'));
    expect(tab.message(tester), placeFoundLabel);
  });

  testWidgets('language data that does not come: the question stays', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    tab.recogniser.supportAfterPrepare = SpeechSupport.needsDownload;
    await tab.tap(tester, findMyPlaceKey);
    await tab.tap(tester, languageDataYesKey);
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    expect(tab.recogniser.requests, isEmpty);
  });

  testWidgets('another chapter: matched, the place kept, and taken back', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, audio: 5);
    tab.narrator = (audio, ms) => (6, estimatedBlock);
    await tab.tap(tester, findMyPlaceKey);
    expect(find.text('This sounds like chapter 7, Title 6.'), findsOneWidget);
    expect(tab.review.calls, isEmpty);
    expect(await tab.heard(tester, 5), isEmpty);
    await tab.tap(tester, matchThisChapterKey);
    expect(tab.review.calls, ['set:5:6']);
    expect(await tab.heard(tester, 5), hasLength(1));
    expect(find.byKey(chapterSuggestionKey), findsNothing);
    await tester.tap(find.text('Undo'));
    await tab.settle(tester);
    expect(tab.review.calls, ['set:5:6', 'undo']);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a match that cannot be saved says so and keeps the line', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, audio: 5);
    tab
      ..narrator = ((audio, ms) => (6, estimatedBlock))
      ..review.editError = StateError('x');
    await tab.tap(tester, findMyPlaceKey);
    await tab.tap(tester, matchThisChapterKey);
    expect(
      find.text('That change could not be saved. Try again.'),
      findsOneWidget,
    );
    expect(find.byKey(chapterSuggestionKey), findsOneWidget);
  });

  testWidgets('works by keyboard; the focus is never lost', (tester) async {
    final tab = await openListeningTab(tester);
    bool on(Key key) => Focus.of(
      tester.element(
        find.descendant(of: find.byKey(key), matching: find.byType(Text)),
      ),
    ).hasPrimaryFocus;
    for (var i = 0; i < 30 && !on(findMyPlaceKey); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tab.settle(tester);
    expect(tab.message(tester), placeFoundLabel);
    expect(on(findMyPlaceKey), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(on(placeUndoKey), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tab.settle(tester);
    expect(find.byKey(placeUndoKey), findsNothing);
    expect(on(findMyPlaceKey), isTrue);
  });

  testWidgets('an unmatched audio chapter: quiet on pause; on request the '
      'chapter is offered and can be matched', (tester) async {
    final tab = await openListeningTab(tester, audio: 5);
    tab
      ..narrator = ((audio, ms) => (6, estimatedBlock))
      ..follow.matches([0, 1, 2, 3, 4, null, 6, 7]);
    tab.review.rows = reviewRows(8, none: {5});
    await tab.settle(tester);
    await tab.pause(tester);
    expect(tab.seen, isEmpty);
    expect(find.byKey(chapterSuggestionKey), findsNothing);
    await tab.tap(tester, findMyPlaceKey);
    expect(find.text('This sounds like chapter 7, Title 6.'), findsOneWidget);
    await tab.tap(tester, matchThisChapterKey);
    expect(tab.review.calls, ['set:5:6']);
    expect(await tab.heard(tester, 5), hasLength(1));
  });

  group('320 points, 200 % text: "Not now" begins below the edge and', () {
    const size = Size(320, 568);
    final notNow = find.byKey(suggestionNotNowKey);

    Future<ListeningTabRig> open(WidgetTester tester) async {
      final tab = await openListeningTab(
        tester,
        audio: 5,
        size: size,
        textScale: 2,
      );
      tab.narrator = (_, _) => (6, estimatedBlock);
      await tab.pause(tester);
      expect(tester.getRect(notNow).bottom, greaterThan(size.height));
      return tab;
    }

    void expectWhollyVisible(WidgetTester tester) {
      final rect = tester.getRect(notNow);
      expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
      expect(rect.right, lessThanOrEqualTo(size.width));
      expect(notNow.hitTestable(), findsOneWidget);
    }

    testWidgets('a finger scrolls to it', (tester) async {
      final tab = await open(tester);
      await tester.drag(find.byKey(listeningBarKey), const Offset(0, -300));
      await tester.pumpAndSettle();
      expectWhollyVisible(tester);
      await tester.tap(notNow);
      await tab.settle(tester);
      expect(notNow, findsNothing);
    });

    testWidgets('the keyboard scrolls to it', (tester) async {
      final tab = await open(tester);
      bool focused() => Focus.of(
        tester.element(
          find.descendant(of: notNow, matching: find.byType(Text)),
        ),
      ).hasPrimaryFocus;
      for (var i = 0; i < 30 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(focused(), isTrue);
      expectWhollyVisible(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tab.settle(tester);
      expect(notNow, findsNothing);
    });

    testWidgets('a screen reader scrolls to it', (tester) async {
      final handle = tester.ensureSemantics();
      final tab = await open(tester);
      final node = tester.getSemantics(notNow);
      expect(node.label, startsWith(notNowLabel));
      tester.semantics.performAction(
        find.semantics.byLabel(node.label),
        SemanticsAction.showOnScreen,
        checkForAction: false,
      );
      await tester.pumpAndSettle();
      expectWhollyVisible(tester);
      tester.semantics.tap(find.semantics.byLabel(node.label));
      await tab.settle(tester);
      expect(notNow, findsNothing);
      handle.dispose();
    });
  });

  for (final dark in [true, false]) {
    final name = dark ? 'dark' : 'light';
    for (final (state, width, scale) in [
      ('ready', 360.0, 1.0),
      ('found', 360.0, 1.0),
      ('not_sure', 360.0, 1.0),
      ('chapter', 360.0, 1.0),
      if (dark) ('chapter_text_200', 320.0, 2.0),
      if (dark) ('language_text_200', 320.0, 2.0),
    ]) {
      testWidgets('golden: $state, $name', (tester) async {
        final tab = await openListeningTab(
          tester,
          dark: dark,
          audio: 5,
          size: Size(width, 640),
          textScale: scale,
          support: state.startsWith('language')
              ? SpeechSupport.needsDownload
              : SpeechSupport.ready,
        );
        if (state == 'not_sure') tab.narrator = (_, _) => null;
        if (state.startsWith('chapter')) {
          tab.narrator = (_, _) => (6, estimatedBlock);
        }
        if (state != 'ready') await tab.tap(tester, findMyPlaceKey);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/listening_${state}_$name.png'),
        );
      }, tags: ['golden']);
    }
  }
}
