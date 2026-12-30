// Listening on play, pause and opening in the Text tab (locate-by-listening
// tasks 6.2, 6.3 and 6.11).
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/auto_scroll_harness.dart';
import '../../../../support/fake_chapter_review_port.dart';
import '../../../../support/listening_tab_harness.dart';
import '../../../../support/paragraph_actions_harness.dart' show driven;
import '../../../../support/real_font_harness.dart';

void main() {
  setUpAll(useRealFonts);

  int global(int audio, int block) => listeningTab.follow.global(audio, block);

  testWidgets('off: nothing asked and play moves nothing; switched on and off '
      'while open', (tester) async {
    final tab = await openListeningTab(tester, on: false);
    // Its place is kept while the matches are read, as ever.
    tab.positionButton.clear();
    await tab.follow.userDrag(tester);
    tab.mark(tester);
    await tab.pause(tester);
    await tab.play(tester);
    expect(tab.following, isFalse);
    tab.expectNothingMoved(tester);
    expect(tab.recogniser.requests, isEmpty);
    expect(tab.positionButton, [true]);
    tab.setOn(true);
    await tab.settle(tester);
    tab.setOn(false);
    await tab.settle(tester);
    // One change each time, without a frame in between.
    expect(tab.positionButton, [true, false, true]);
  });

  testWidgets(
    'a pause moves the marker and the text, says so once, and offers no Undo',
    (tester) async {
      final tab = await openListeningTab(tester);
      expect(tab.markerAt, global(1, estimatedBlock));
      tab.follow.rig.said.clear();
      await tab.pause(tester);
      expect(tab.recogniser.requests, hasLength(1));
      expect(tab.seen, isEmpty);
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
    tab.follow.seekTo(saidMs - 80000);
    await tab.settle(tester);
    await tab.pause(tester);
    expect(await tab.heard(tester, 1), hasLength(1));
    await tab.play(tester);
    // Paused and still: only the new estimate can move the text. The fake
    // hears whole words of 400 ms: 200 ms later the last one is in its window.
    tab.recogniser.answer = null;
    tab.follow
      ..seekTo(saidMs + 200)
      ..setPlaying(false);
    await tab.settle(tester);
    expect(tab.markerAt, global(1, last - 1), reason: 'no answer yet');
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.last));
    await tab.settle(tester);
    final heard = await tab.heard(tester, 1);
    expect(heard, hasLength(2));
    expect(heard.last.wordOffset, listeningChapterMs ~/ 400, reason: 'all');
    expect(tab.markerAt, global(1, last));
    expect(tab.follow.markerBlock(tester), global(1, last), reason: 'in view');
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
      'mark and not the text, and play brings it back', (tester) async {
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
    await tab.play(tester);
    tab.expectBackAt(tester, 1, narratedBlock);
    expect(tab.recogniser.requests, hasLength(1), reason: 'a point is near');
  });

  group('play brings the text back', () {
    /// Paused, and reading elsewhere, in text chapter 5.
    Future<ListeningTabRig> away(
      WidgetTester tester, {
      SpeechSupport support = SpeechSupport.ready,
    }) async {
      final tab = await openListeningTab(tester, support: support);
      await tab.pauseUnheard(tester);
      await tab.follow.userDrag(tester);
      await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
      await tab.settle(tester);
      expect(tab.following, isFalse);
      tab.mark(tester);
      return tab;
    }

    testWidgets('at once, and it stays there without a place', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      tab.follow.rig.said.clear();
      await tab.play(tester);
      expect(tab.recogniser.isRunning, isTrue);
      tab.expectBackAt(tester, 1, estimatedBlock);
      tab.recogniser.complete(const SpeechWindowWords([]));
      await tab.settle(tester);
      tab.expectBackAt(tester, 1, estimatedBlock);
      expect(tab.positionButton, [false]);
      expect(tab.follow.rig.said.where((s) => s == followingAgain), [
        followingAgain,
      ]);
    });

    testWidgets('before the second that play has to last', (tester) async {
      final tab = await away(tester);
      tab.follow.setPlaying(true);
      await tab.let(tester, const Duration(milliseconds: 700));
      expect(tab.recogniser.requests, isEmpty);
      expect(tab.following, isTrue);
      expect(tab.follow.controller.location!.chapterIndex, 1);
    });

    testWidgets('and to the place that is found then', (tester) async {
      final tab = await away(tester);
      await tab.play(tester);
      expect(tab.recogniser.requests, hasLength(1));
      // Two scrolls are at least 2 seconds apart.
      await tab.settle(tester);
      tab.expectBackAt(tester, 1, narratedBlock);
    });

    testWidgets('also when listening fails', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = (_) =>
          const SpeechWindowFailed(SpeechWindowFailure.audioUnreadable);
      await tab.play(tester);
      expect(tab.seen, isEmpty);
      tab.expectBackAt(tester, 1, estimatedBlock);
    });

    testWidgets('also when a seek cancels it', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      await tab.play(tester);
      tab.follow.seekTo(listeningPositionMs + 10 * 16000);
      await tab.settle(tester);
      expect(tab.recogniser.cancelled, 1);
      tab.expectBackAt(tester, 1, estimatedBlock + 10);
    });

    testWidgets('again after another scroll while it listens', (tester) async {
      final tab = await away(tester);
      tab.recogniser.answer = null;
      await tab.play(tester);
      await tab.follow.userDrag(tester, dy: 900);
      expect(tab.following, isFalse);
      await tab.pause(tester);
      expect(tab.following, isFalse);
      await tab.play(tester);
      expect(tab.recogniser.requests, hasLength(1));
      expect(tab.recogniser.cancelled, 0);
      tab
        ..expectBackAt(tester, 1, estimatedBlock)
        ..recogniser.complete(tab.hear(tab.recogniser.requests.single));
      await tab.settle(tester);
      tab.expectBackAt(tester, 1, narratedBlock);
    });

    for (final (name, prepare) in [
      (
        'a hot device',
        (ListeningTabRig tab) =>
            tab.recogniser.loadNow = const DeviceLoad(hot: true),
      ),
      (
        'low power mode',
        (ListeningTabRig tab) =>
            tab.recogniser.loadNow = const DeviceLoad(lowPower: true),
      ),
      (
        'the sleep timer',
        (ListeningTabRig tab) => tab.sleep = const SleepTimerState(
          status: SleepTimerStatus.running,
          counting: true,
          remaining: Duration(seconds: 20),
        ),
      ),
    ]) {
      testWidgets('with $name too, without a recognition', (tester) async {
        final tab = await away(tester);
        prepare(tab);
        await tab.play(tester);
        expect(tab.recogniser.requests, isEmpty);
        tab.expectBackAt(tester, 1, estimatedBlock);
      });
    }

    testWidgets('not while the cover is showing', (tester) async {
      final tab = await away(tester);
      tab.follow.shownNotifier.value = false;
      await tab.settle(tester);
      tab.follow.rig.said.clear();
      await tab.play(tester);
      await tab.pause(tester);
      expect(tab.recogniser.requests, isEmpty);
      expect(tab.follow.rig.said, isEmpty);
    });

    testWidgets('while a question waits it does not: the position button is '
        'there', (tester) async {
      final tab = await away(tester, support: SpeechSupport.needsDownload);
      expect(find.byKey(languageDataYesKey), findsOneWidget);
      expect(find.byKey(followIndicatorKey), findsOneWidget);
      await tab.play(tester);
      expect(tab.following, isFalse);
      tab.expectNothingMoved(tester);
    });

    testWidgets('pause does not, also when it finds the place', (tester) async {
      final tab = await away(tester);
      await tab.play(tester);
      tab.follow.seekTo(listeningPositionMs + 2 * 60 * 1000);
      await tab.settle(tester);
      await tab.follow.userDrag(tester);
      await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
      await tab.settle(tester);
      tab.follow.marked = tab.follow.controller.location;
      await tab.pause(tester);
      expect(await tab.heard(tester, 1), hasLength(2));
      expect(tab.following, isFalse);
      expect(tab.follow.controller.location, tab.follow.marked);
    });
  });

  testWidgets('a pause that finds nothing says nothing and moves nothing', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    tab.narrator = (_, _) => null;
    tab.follow.rig.said.clear();
    await tab.pause(tester);
    expect(tab.recogniser.requests, hasLength(1));
    expect(tab.seen, isEmpty);
    expect(tab.follow.rig.said, isEmpty);
    tab.expectNothingMoved(tester);
  });

  testWidgets('a text without words to search: the position button stays', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, searchable: false);
    expect(followIndicatorText(tester), '$kFollowingLabel, on');
    await tab.follow.userDrag(tester);
    expect(tab.follow.rig.said.last, '$kEstimatedPositionLabel, off');
    await tab.pause(tester);
    await tab.play(tester);
    expect(tab.following, isFalse);
    await tab.follow.tapIndicator(tester);
    expect(tab.following, isTrue);
  });

  testWidgets('the text stays with a listener who scrolls meanwhile', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.answer = null;
    await tab.pause(tester);
    await tab.follow.userDrag(tester);
    final at = tab.follow.controller.location;
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.settle(tester);
    expect(await tab.heard(tester, 1), hasLength(1));
    expect(tab.following, isFalse);
    expect(tab.follow.controller.location, at);
  });

  testWidgets('a file with an uncertain clock: silent, without a second '
      'try', (tester) async {
    final tab = await openListeningTab(tester);
    tab.recogniser.unreliableFiles.add('/books/0.mp3');
    tab.follow.rig.said.clear();
    await tab.pause(tester);
    tab.follow.seekTo(listeningPositionMs + 60000);
    await tab.play(tester);
    expect(tab.seen, isEmpty);
    expect(tab.follow.rig.said, isEmpty);
    expect(tab.recogniser.requests, hasLength(1));
    expect(tab.attempts.map((a) => a.problem).toSet(), {
      ListeningProblem.fileUnsuitable,
    });
  });

  testWidgets('Android: a safeguard on a pause is told, once', (tester) async {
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

  testWidgets('language data of the text: asked for once, loaded after a yes, '
      'then the place is found', (tester) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    final question = listeningDownloadQuestion('English');
    expect(tab.message(tester), question);
    expect(tab.recogniser.prepared, isEmpty);
    await tab.pause(tester);
    expect(tab.follow.rig.said.where((s) => s == question), hasLength(1));
    await tab.tap(tester, languageDataYesKey);
    expect(tab.recogniser.prepared, ['en']);
    expect(tab.recogniser.lastLanguagesInUse, contains('en'));
    expect(await tab.heard(tester, 1), hasLength(1));
    expect(tab.markerAt, global(1, narratedBlock));
    expect(find.byKey(followIndicatorKey), findsNothing);
  });

  testWidgets('"Not now" to the data while listening is on: that language '
      'only, not asked again, the estimate serves', (tester) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    await tab.tap(tester, languageDataNoKey);
    expect(
      tab.message(tester),
      listeningLanguageDeclined(SearchStrings.languageName('en') ?? 'en'),
    );
    expect(await tab.choice(tester), ListeningChoice.on);
    expect(
      await driven(
        tester,
        () =>
            ListeningSetting(DriftSettingsStore(tab.follow.db!))
                .declinedLanguages(),
      ),
      {'en'},
    );
    expect(tab.recogniser.prepared, isEmpty);
    expect(find.byKey(languageDataYesKey), findsNothing);
    await tab.pause(tester);
    await tab.play(tester);
    expect(find.byKey(languageDataYesKey), findsNothing);
    expect(find.byKey(followIndicatorKey), findsOneWidget);
  });

  testWidgets('turning the switch off and on forgets the declined languages', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    await tab.tap(tester, languageDataNoKey);
    tab.setOn(false);
    await tab.settle(tester);
    tab.setOn(true);
    await tab.settle(tester);
    expect(
      await driven(
        tester,
        () =>
            ListeningSetting(DriftSettingsStore(tab.follow.db!))
                .declinedLanguages(),
      ),
      isEmpty,
    );
  });

  testWidgets('language data that does not come: the question stays', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    tab.recogniser.supportAfterPrepare = SpeechSupport.needsDownload;
    await tab.tap(tester, languageDataYesKey);
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    expect(tab.recogniser.requests, isEmpty);
  });

  testWidgets('a permission that is refused after a yes is explained', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsPermission,
    );
    tab.recogniser.supportAfterPrepare = SpeechSupport.permissionRefused;
    await tab.tap(tester, listeningOfferYesKey);
    expect(
      tab.message(tester),
      listeningProblemText(ListeningProblem.permissionRefused),
    );
    expect(tab.recogniser.requests, isEmpty);
  });

  testWidgets('another chapter: matched, the place kept, and taken back', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, audio: 5);
    tab.narrator = (audio, ms) => (6, estimatedBlock);
    await tab.pause(tester);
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
    await tab.pause(tester);
    await tab.tap(tester, matchThisChapterKey);
    expect(
      find.text('That change could not be saved. Try again.'),
      findsOneWidget,
    );
    expect(find.byKey(chapterSuggestionKey), findsOneWidget);
  });

  testWidgets('the focus is not lost with the button that was used', (
    tester,
  ) async {
    final tab = await openChapterSuggestion(tester);
    await tab.tapText(tester, notNowLabel);
    expect(find.byKey(chapterSuggestionKey), findsNothing);
    expect(tab.contentsHasFocus(tester), isTrue);
  });

  testWidgets('an unmatched audio chapter: nothing listens and no chapter is '
      'offered; play follows again', (tester) async {
    final tab = await openListeningTab(tester, audio: 5);
    tab
      ..narrator = ((audio, ms) => (6, estimatedBlock))
      ..follow.matches([0, 1, 2, 3, 4, null, 6, 7]);
    tab.review.rows = reviewRows(8, none: {5});
    await tab.settle(tester);
    await tab.follow.userDrag(tester);
    await tab.pause(tester);
    expect(tab.following, isFalse);
    await tab.play(tester);
    expect(tab.following, isTrue);
    expect(tab.seen, [kFollowNoMatchNote], reason: 'not about listening');
    expect(tab.recogniser.requests, isEmpty);
    expect(find.byKey(chapterSuggestionKey), findsNothing);
  });

  group('320 points, 200 % text: "Not now" begins below the edge and', () {
    const size = Size(320, 340);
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

  testWidgets('a message stays longer for a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsPermission,
    );
    tab.recogniser.supportAfterPrepare = SpeechSupport.permissionRefused;
    await tab.tap(tester, listeningOfferYesKey);
    await tab.letMessageGo(tester);
    expect(
      tab.message(tester),
      listeningProblemText(ListeningProblem.permissionRefused),
    );
    await tab.let(tester, passingMessageTimeAssisted);
    expect(tab.message(tester), isNull);
  });

  testWidgets('390 points: one row above the text and nothing under it, also '
      'after a place was found', (tester) async {
    final tab = await openListeningTab(tester, size: const Size(390, 640));
    double page() => tester.getSize(find.byType(CustomScrollView)).height;
    expect(page(), 640 - 48);
    expect(tester.getSize(find.byType(ReaderTopRow)).height, 48);
    await tab.pause(tester);
    expect(tab.markerAt, global(1, narratedBlock));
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
      lessThanOrEqualTo(tester.getRect(contents).left - 48),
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

  for (final dark in [true, false]) {
    final name = dark ? 'dark' : 'light';
    for (final (state, width, scale) in [
      ('ready', 390.0, 1.0),
      ('found', 390.0, 1.0),
      ('unavailable', 390.0, 1.0),
      ('language', 390.0, 1.0),
      ('chapter', 390.0, 1.0),
      if (dark) ('found_text_200', 320.0, 2.0),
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
        if (state.startsWith('chapter')) {
          tab.narrator = (_, _) => (6, estimatedBlock);
        }
        if (state != 'ready') await tab.pause(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/listening_${state}_$name.png'),
        );
      }, tags: ['golden']);
    }
  }
}
