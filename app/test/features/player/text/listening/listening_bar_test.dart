// "Find my place" in the Text tab (locate-by-listening tasks 6.2 and 6.3).
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/auto_scroll_harness.dart';
import '../../../../support/estimate_a11y_harness.dart'
    show performCustomAction;
import '../../../../support/fake_chapter_review_port.dart';
import '../../../../support/listening_tab_harness.dart';
import '../../../../support/real_font_harness.dart';

void main() {
  setUpAll(useRealFonts);

  int global(int audio, int block) => listeningTab.follow.global(audio, block);

  testWidgets('off: no ear, nothing asked; switched on and off while open', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: false);
    // Its place is kept while the matches are read, as ever.
    tab.positionButton.clear();
    await tab.pause(tester);
    expect(find.byKey(findMyPlaceKey), findsNothing);
    expect(tab.recogniser.requests, isEmpty);
    expect(tab.positionButton, [true]);
    tab.setOn(true);
    await tab.settle(tester);
    expect(find.byKey(findMyPlaceKey), findsOneWidget);
    tab.setOn(false);
    await tab.settle(tester);
    expect(find.byKey(findMyPlaceKey), findsNothing);
    // One change each time, without a frame in between.
    expect(tab.positionButton, [true, false, true]);
  });

  testWidgets(
    'a pause moves the marker and the text, says so once, and offers no Undo',
    (tester) async {
      final tab = await openListeningTab(tester);
      expect(tab.markerAt, global(1, estimatedBlock));
      expect(tab.ear(tester).state, EarState.none);
      tab.follow.rig.said.clear();
      await tab.pause(tester);
      expect(tab.recogniser.requests, hasLength(1));
      expect(tab.seen, isEmpty);
      expect(tab.ear(tester).state, EarState.found);
      expect(tab.follow.rig.said, [placeFoundLabel]);
      expect(tab.markerAt, global(1, narratedBlock));
      expect(tab.follow.controller.location, isNot(tab.follow.marked));
      expect(await tab.heard(tester, 1), hasLength(1));
      expect(find.textContaining('Undo'), findsNothing);
      expect(find.byKey(listeningBarKey), findsNothing);
    },
  );

  testWidgets('a place found right after a scroll is shown', (tester) async {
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
    expect(tab.ear(tester).value, placeFoundLabel);
    expect(tab.markerAt, global(1, narratedBlock + steps));
    expect(follow.markerBlock(tester), tab.markerAt, reason: 'in view');
  });

  testWidgets('paused at the last words of a chapter whose audio goes on: the '
      'text is at them', (tester) async {
    // The narrator is two paragraphs (32 seconds) ahead of the proportion.
    const blockMs = 16000;
    const last = listeningChapterMs ~/ blockMs - 1;
    const saidMs = (last - 1) * blockMs;
    final tab = await openListeningTab(tester);
    tab.narrator = (audio, ms) {
      final block = ms ~/ blockMs + 2;
      return block > last ? null : (audio, block);
    };
    tab.follow.seekTo(saidMs - 40000);
    await tab.settle(tester);
    await tab.tap(tester, findMyPlaceKey);
    expect(await tab.heard(tester, 1), hasLength(1));
    // Paused and still: only the new estimate can move the text. The fake
    // hears whole words of 400 ms: 200 ms later the last one is in its window.
    tab.follow
      ..seekTo(saidMs + 200)
      ..setPlaying(false);
    await tab.settle(tester);
    expect(tab.markerAt, global(1, last - 1), reason: 'before listening');
    await tab.tap(tester, findMyPlaceKey);
    final heard = await tab.heard(tester, 1);
    expect(heard, hasLength(2));
    expect(heard.last.wordOffset, listeningChapterMs ~/ 400, reason: 'all');
    expect(tab.markerAt, global(1, last));
    expect(tab.follow.markerBlock(tester), global(1, last), reason: 'in view');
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

  for (final on in [true, false]) {
    testWidgets(
      on
          ? 'opens at the audio and follows, also where the listener had '
                'scrolled away before'
          : 'off: opens where the listener had scrolled to before',
      (tester) async {
        const left = TextLocation(chapterIndex: 1, blockIndex: 2);
        final tab = await openListeningTab(
          tester,
          on: on,
          at: listeningPositionMs,
          leftAt: left,
          hears: false,
        );
        expect(tab.following, isTrue);
        expect(tab.markerAt, global(1, estimatedBlock));
        if (on) {
          tab.expectBackAt(tester, 1, estimatedBlock);
        } else {
          expect(tab.follow.controller.location!.blockIndex, left.blockIndex);
        }
      },
    );
  }

  testWidgets('follows from the start; a scroll ends it, a pause moves the '
      'mark and not the text, and the ear brings it back', (tester) async {
    final tab = await openListeningTab(tester, at: 1000);
    expect(tab.following, isTrue);
    tab.follow.seekTo(listeningPositionMs);
    await tab.settle(tester);
    tab.expectBackAt(tester, 1, estimatedBlock);
    await tab.follow.userDrag(tester, dy: 300);
    expect(tab.following, isFalse);
    tab.follow.marked = tab.follow.controller.location;
    await tab.pause(tester);
    expect(tab.markerAt, global(1, narratedBlock));
    expect(tab.follow.controller.location, tab.follow.marked);
    await tab.tap(tester, findMyPlaceKey);
    tab.expectBackAt(tester, 1, narratedBlock);
  });

  group('the ear brings the text back', () {
    /// Reading elsewhere, in text chapter 5.
    Future<ListeningTabRig> away(
      WidgetTester tester, {
      SpeechSupport support = SpeechSupport.ready,
    }) async {
      final tab = await openListeningTab(tester, support: support);
      await tab.follow.userDrag(tester);
      await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
      await tab.settle(tester);
      expect(tab.following, isFalse);
      return tab;
    }

    testWidgets('at once, and it stays there without a place', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      await tab.tap(tester, findMyPlaceKey);
      expect(tab.ear(tester).state, EarState.working);
      tab.expectBackAt(tester, 1, estimatedBlock);
      tab.recogniser.complete(const SpeechWindowWords([]));
      await tab.settle(tester);
      expect(tab.ear(tester).state, EarState.notFound);
      tab.expectBackAt(tester, 1, estimatedBlock);
      expect(tab.positionButton, [false]);
    });

    testWidgets('also when it fails', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = (_) =>
          const SpeechWindowFailed(SpeechWindowFailure.audioUnreadable);
      await tab.tap(tester, findMyPlaceKey);
      expect(tab.ear(tester).state, EarState.notFound);
      tab.expectBackAt(tester, 1, estimatedBlock);
    });

    testWidgets('also when a seek cancels it', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      await tab.tap(tester, findMyPlaceKey);
      tab.follow.seekTo(listeningPositionMs + 10 * 16000);
      await tab.settle(tester);
      expect(tab.recogniser.cancelled, 1);
      tab.expectBackAt(tester, 1, estimatedBlock + 10);
    });

    testWidgets('again with a second tap while it listens', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      await tab.tap(tester, findMyPlaceKey);
      await tab.follow.userDrag(tester, dy: 900);
      expect(tab.following, isFalse);
      await tab.tap(tester, findMyPlaceKey);
      expect(tab.recogniser.requests, hasLength(1));
      tab
        ..expectBackAt(tester, 1, estimatedBlock)
        ..recogniser.complete(tab.hear(tab.recogniser.requests.single));
      await tab.settle(tester);
      tab.expectBackAt(tester, 1, narratedBlock);
    });

    testWidgets('while a question waits; a scroll after the yes counts', (
      tester,
    ) async {
      final tab = await away(tester, support: SpeechSupport.needsDownload);
      await tab.tap(tester, findMyPlaceKey);
      expect(find.byKey(languageDataYesKey), findsOneWidget);
      expect(tab.positionButton, [false]);
      tab
        ..expectBackAt(tester, 1, estimatedBlock)
        ..recogniser.answer = null;
      await tester.tap(find.byKey(languageDataYesKey));
      await tester.pump();
      await tab.follow.userDrag(tester);
      final at = tab.follow.controller.location;
      await tab.settle(tester);
      tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
      await tab.settle(tester);
      expect(tab.ear(tester).state, EarState.found);
      expect(tab.following, isFalse);
      expect(tab.follow.controller.location, at);
    });

    testWidgets('by keyboard', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      bool focused() =>
          Focus.of(tester.element(find.byType(EarIcon))).hasPrimaryFocus;
      for (var i = 0; i < 30 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tab.settle(tester);
      expect(focused(), isTrue);
      tab.expectBackAt(tester, 1, estimatedBlock);
    });

    testWidgets('but not a place found by itself', (tester) async {
      final tab = await away(tester);
      tab.follow.marked = tab.follow.controller.location;
      await tab.pause(tester);
      expect(tab.ear(tester).state, EarState.found);
      expect(tab.following, isFalse);
      expect(tab.follow.controller.location, tab.follow.marked);
    });
  });

  testWidgets('a text without words to search: the position button stays, and '
      'the ear offers nothing it cannot do', (tester) async {
    final handle = tester.ensureSemantics();
    final tab = await openListeningTab(tester, searchable: false);
    expect(tab.ear(tester).state, EarState.unavailable);
    expect(followIndicatorText(tester), '$kFollowingLabel, on');
    final ear = tester.getSemantics(find.byKey(findMyPlaceKey));
    expect(ear.hint, isEmpty);
    expect(
      ear.getSemanticsData().customSemanticsActionIds ?? const <int>[],
      isEmpty,
    );
    await tab.follow.userDrag(tester);
    expect(tab.follow.rig.said.last, '$kEstimatedPositionLabel, off');
    await tab.follow.tapIndicator(tester);
    expect(tab.following, isTrue);
    handle.dispose();
  });

  testWidgets('the text stays with a listener who scrolls meanwhile', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.answer = null;
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.ear(tester).value, listeningNowLabel);
    await tab.follow.userDrag(tester);
    final at = tab.follow.controller.location;
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.settle(tester);
    expect(tab.ear(tester).value, placeFoundLabel);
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

  testWidgets('Android without the permission: a reason, never a question', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      android: true,
      support: SpeechSupport.needsPermission,
    );
    await tab.pause(tester);
    expect(tab.seen, isEmpty, reason: 'silent on pause');
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.message(tester), microphoneNeededLabel);
    expect(find.byKey(languageDataYesKey), findsNothing);
    expect(tab.recogniser.prepared, isEmpty);
    expect(tab.recogniser.requests, isEmpty);
  });

  testWidgets('Android: a safeguard on a pause is told although nobody asked, '
      'once', (tester) async {
    final tab = await openListeningTab(tester, android: true);
    tab.recogniser.answer = (_) {
      tab.recogniser.supportNow = SpeechSupport.microphoneRisk;
      return const SpeechWindowFailed(SpeechWindowFailure.notReady);
    };
    tab.follow.rig.said.clear();
    await tab.pause(tester);
    final words = listeningProblemText(ListeningProblem.microphoneRisk);
    expect(tab.message(tester), words);
    expect(tab.follow.rig.said.where((s) => s == words), hasLength(1));
    expect(
      tab.follow.container.read(listeningSwitchProvider).requireValue.on,
      isFalse,
    );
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
    expect(tab.ear(tester).value, placeFoundLabel);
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
        find.descendant(
          of: find.byKey(key),
          matching: find.byWidgetPredicate((w) => w is Text || w is EarIcon),
        ),
      ),
    ).hasPrimaryFocus;
    for (var i = 0; i < 30 && !on(findMyPlaceKey); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tab.settle(tester);
    expect(tab.ear(tester).value, placeFoundLabel);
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
    expect(tab.seen, [kFollowNoMatchNote], reason: 'not about listening');
    expect(find.byKey(chapterSuggestionKey), findsNothing);
    await tab.tap(tester, findMyPlaceKey);
    expect(find.text('This sounds like chapter 7, Title 6.'), findsOneWidget);
    await tab.tap(tester, matchThisChapterKey);
    expect(tab.review.calls, ['set:5:6']);
    expect(await tab.heard(tester, 5), hasLength(1));
  });

  group('320 points, 200 % text: "Not now" begins below the edge and', () {
    const size = Size(320, 440);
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

  testWidgets('what the ear shows holds while the chapter plays on, and ends '
      'with a seek and with the chapter', (tester) async {
    final tab = await openListeningTab(tester);
    EarState ear() => tab.ear(tester).state;
    Future<void> playOn(int seconds) async {
      tab.follow.setPlaying(true);
      for (var i = 0; i < seconds; i++) {
        tab.follow.seekTo(tab.follow.positionMs + 1000);
        await tab.let(tester, const Duration(seconds: 1));
      }
    }

    await tab.tap(tester, findMyPlaceKey);
    await playOn(40);
    expect(ear(), EarState.found);
    tab.follow.seekTo(tab.follow.positionMs + 30000);
    await tab.settle(tester);
    expect(ear(), EarState.none);

    tab.narrator = (_, _) => null;
    await tab.tap(tester, findMyPlaceKey);
    await playOn(40);
    expect(ear(), EarState.notFound);
    // Tried again, also from the red ear.
    tab.narrator = (audio, ms) => (audio, ms ~/ 16000 + 2);
    await tab.tap(tester, findMyPlaceKey);
    expect(ear(), EarState.found);
    tab.follow.audio(2);
    await tab.settle(tester);
    expect(ear(), EarState.none);
  });

  testWidgets('a reason moves no line, goes by itself, and can be read again '
      'by a long press, the keyboard and a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    final tab = await openListeningTab(tester);
    tab.narrator = (_, _) => null;
    final page = tester.getRect(find.byType(CustomScrollView));
    await tab.tapText(tester, findMyPlaceLabel);
    expect(tab.message(tester), placeNotSureLabel);
    expect(tester.getRect(find.byType(CustomScrollView)), page);
    tab.expectNothingMoved(tester);
    await tab.letMessageGo(tester);
    expect(tab.message(tester), isNull);

    tab.follow.rig.said.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(tab.message(tester), placeNotSureLabel);
    expect(tab.follow.rig.said, [placeNotSureLabel]);
    await tester.tap(find.text(placeNotSureLabel));
    await tester.pump();
    expect(tab.message(tester), isNull, reason: 'a tap takes it away');

    performCustomAction(
      tester.getSemantics(find.byKey(findMyPlaceKey)),
      sayWhyLabel,
    );
    await tester.pump();
    expect(tab.message(tester), placeNotSureLabel);
    expect(tab.recogniser.requests, hasLength(1), reason: 'never a new try');
    // Seen elsewhere, it is not waiting when the listener comes back.
    tab.follow.shownNotifier.value = false;
    await tester.pump();
    expect(tab.message(tester), isNull);
    handle.dispose();
  });

  testWidgets('the reason stays longer for a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final tab = await openListeningTab(tester);
    tab.narrator = (_, _) => null;
    await tab.tap(tester, findMyPlaceKey);
    await tab.letMessageGo(tester);
    expect(tab.message(tester), placeNotSureLabel);
    await tab.let(tester, passingMessageTimeAssisted);
    expect(tab.message(tester), isNull);
  });

  testWidgets('with reduced motion the ear stands still while it listens', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final tab = await openListeningTab(tester);
    tab.recogniser.answer = null;
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.ear(tester).state, EarState.working);
    double turned() => tester
        .widget<RotationTransition>(
          find.descendant(
            of: find.byKey(findMyPlaceKey),
            matching: find.byType(RotationTransition),
          ),
        )
        .turns
        .value;
    final before = turned();
    await tester.pump(const Duration(milliseconds: 300));
    expect(turned(), before);
  });

  testWidgets('390 points: one row above the text and nothing under it, also '
      'after a place was found', (tester) async {
    final tab = await openListeningTab(tester, size: const Size(390, 640));
    double page() => tester.getSize(find.byType(CustomScrollView)).height;
    expect(page(), 640 - 48);
    expect(tester.getSize(find.byType(ReaderTopRow)).height, 48);
    await tab.tap(tester, findMyPlaceKey);
    expect(tab.ear(tester).state, EarState.found);
    expect(page(), 640 - 48);
  });

  testWidgets('a long title in the width of an iPhone: beside the buttons, all '
      'of it on a tap; with large text under them', (tester) async {
    var asked = 0;
    Future<void> row(double scale) => tester.pumpWidget(
      MaterialApp(
        theme: GolpoTheme.dark(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 340,
                child: ReaderTopRow(
                  title: 'CHAPTER FIVE: Zero. Zero. It is Not Gonna Happen.',
                  onFullTitle: () => asked++,
                  ear: const SizedBox.square(dimension: 48),
                  position: const SizedBox.square(dimension: 48),
                  onContents: () {},
                  onAppearance: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final title = find.byKey(readerChapterTitleKey);
    final contents = find.byKey(readerContentsButtonKey);
    await row(1);
    expect(tester.getSize(find.byType(ReaderTopRow)).height, 48);
    expect(
      tester.getRect(title).right,
      lessThanOrEqualTo(tester.getRect(contents).left - 96),
    );
    await tester.tap(title);
    expect(asked, 1);
    await row(2);
    expect(
      tester.getRect(title).top,
      greaterThanOrEqualTo(tester.getRect(contents).bottom),
    );
    expect(tester.getRect(title).width, greaterThan(200));
  });

  test('every state has its own words, and 3 to 1 against the page', () {
    for (final theme in [GolpoTheme.dark(), GolpoTheme.light()]) {
      final page = theme.scaffoldBackgroundColor.computeLuminance();
      for (final state in EarState.values) {
        final ink = ListeningEar.colorOf(
          state,
          theme.colorScheme,
        ).computeLuminance();
        final (light, dark) = ink > page ? (ink, page) : (page, ink);
        expect(
          (light + 0.05) / (dark + 0.05),
          greaterThan(3),
          reason: '$state',
        );
      }
    }
  });

  for (final dark in [true, false]) {
    final name = dark ? 'dark' : 'light';
    for (final (state, width, scale) in [
      ('ready', 390.0, 1.0),
      ('working', 390.0, 1.0),
      ('found', 390.0, 1.0),
      ('not_found', 390.0, 1.0),
      ('not_found_later', 390.0, 1.0),
      ('unavailable', 390.0, 1.0),
      ('language', 390.0, 1.0),
      ('chapter', 390.0, 1.0),
      if (dark) ('found_text_200', 320.0, 2.0),
      if (dark) ('not_found_text_200', 320.0, 2.0),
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
          sentences: state.startsWith('found'),
          support: state.startsWith('language')
              ? SpeechSupport.needsDownload
              : state == 'unavailable'
              ? SpeechSupport.languageUnsupported
              : SpeechSupport.ready,
        );
        if (state.startsWith('not_found')) tab.narrator = (_, _) => null;
        if (state == 'working') tab.recogniser.answer = null;
        if (state.startsWith('chapter')) {
          tab.narrator = (_, _) => (6, estimatedBlock);
        }
        if (state != 'ready') await tab.tap(tester, findMyPlaceKey);
        if (state == 'not_found_later') await tab.letMessageGo(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/listening_${state}_$name.png'),
        );
      }, tags: ['golden']);
    }
  }
}
