// When the place of the audio is marked in the text: after play and pause, and
// after a tap on the position button (locate-by-listening tasks 6.10 and 6.11).
// How it looks is in reader_highlight_test.dart.
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/auto_scroll_harness.dart';
import '../../../../support/listening_tab_harness.dart';
import '../../../../support/reader_highlight_checks.dart';
import '../../../../support/real_font_harness.dart';

const _tick = Duration(milliseconds: 100);

/// Lets [time] pass; whether anything was marked meanwhile.
Future<bool> _markedWithin(WidgetTester tester, Duration time) async {
  var marked = false;
  for (var t = Duration.zero; t < time; t += _tick) {
    await listeningTab.let(tester, _tick);
    marked |= markedText(tester) != null;
  }
  return marked;
}

/// Pauses and waits for the mark.
Future<void> _find(WidgetTester tester) async {
  listeningTab.follow.setPlaying(false);
  await listeningTab.untilMarked(tester);
}

String get _heardSentence => listeningTab.heardSentence;

double _scrolled(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

void _expectOnPage(WidgetTester tester) {
  final page = tester.getRect(find.byType(CustomScrollView)).inflate(1);
  final lines = markedLines(tester);
  expect(lines, isNotEmpty);
  for (final line in lines) {
    expect(page.top <= line.top && line.bottom <= page.bottom, isTrue);
  }
}

void main() {
  setUpAll(useRealFonts);

  for (final scale in [1.0, 2.0]) {
    testWidgets('a pause, text at $scale: the sentence that was heard, for 3 '
        'seconds from when the text is there', (tester) async {
      final tab = await openListeningTab(
        tester,
        sentences: true,
        textScale: scale,
      );
      tab.recogniser.answer = null;
      tab.follow.rig.said.clear();
      tab.follow.setPlaying(false);
      expect(
        await _markedWithin(tester, const Duration(seconds: 3)),
        isFalse,
        reason: 'not at the estimate',
      );
      tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
      await tab.untilMarked(tester);
      expect(markedText(tester), _heardSentence);
      if (scale == 1) {
        _expectOnPage(tester);
      } else {
        // Ten words are ten lines here. What was heard stays where the text
        // follows it, and as many lines before it as fit are on the page.
        final page = tester.getRect(find.byType(CustomScrollView));
        final lines = markedLines(tester);
        final last = (lines.last.bottom - page.top) / page.height;
        final oneLine = (lines[1].top - lines[0].top) / page.height;
        expect(last, greaterThan(kAutoScrollZoneBottom - 0.01));
        expect(last, lessThan(kAutoScrollZoneBottom + oneLine + 0.01));
      }
      final at = _scrolled(tester);
      await tab.let(tester, const Duration(milliseconds: 2600));
      expect(markStrength(tester), 1);
      expect(_scrolled(tester), at, reason: 'the text had arrived');
      await tab.let(tester, const Duration(milliseconds: 800));
      expect(markedText(tester), isNull);
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
      expect(tab.follow.rig.said, [placeFoundLabel]);
      expect(find.textContaining('Undo'), findsNothing);
    });
  }

  testWidgets('play after reading elsewhere: the text comes back first', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, sentences: true);
    await tab.pauseUnheard(tester);
    await tab.follow.userDrag(tester);
    await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
    await tab.settle(tester);
    tab.follow.setPlaying(true);
    await tab.untilMarked(tester);
    expect(markedText(tester), _heardSentence);
    _expectOnPage(tester);
    tab.expectBackAt(tester, 1, narratedBlock);
  });

  testWidgets('a place that is known: at once a second after play, and nothing '
      'is recognised', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    await _find(tester);
    await tab.let(tester, const Duration(seconds: 5));
    tab.follow.setPlaying(true);
    final took = await tab.untilMarked(tester);
    expect(took, lessThan(const Duration(milliseconds: 1600)));
    expect(markedText(tester), _heardSentence);
    expect(tab.recogniser.requests, hasLength(1));
    // Forty seconds on the point is still near.
    await tab.playOnFor(tester, const Duration(seconds: 40));
    expect(markedText(tester), isNull);
    tab.follow.setPlaying(false);
    await tab.untilMarked(tester);
    expect(markedText(tester), isNot(_heardSentence));
    expect(tab.recogniser.requests, hasLength(1));
  });

  testWidgets('a known place is marked in low power mode too', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    await _find(tester);
    await tab.let(tester, const Duration(seconds: 5));
    tab.recogniser.loadNow = const DeviceLoad(lowPower: true);
    tab.follow.setPlaying(true);
    await tab.untilMarked(tester);
    expect(markedText(tester), _heardSentence);
  });

  testWidgets('an answer that comes while the book plays on: the sentence the '
      'audio has reached', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    tab.recogniser.answer = null;
    await tab.pause(tester);
    tab.follow.setPlaying(true);
    await tab.playOnFor(tester, const Duration(seconds: 8));
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.untilMarked(tester);
    expect(markedText(tester), tab.wordsOf(1, narratedBlock, 30, 40));
    expect(tab.recogniser.requests, hasLength(1));
    expect(await _markedWithin(tester, const Duration(seconds: 1)), isTrue);
  });

  testWidgets('play and pause pressed quickly: marked once', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    for (var i = 0; i < 3; i++) {
      tab.follow.setPlaying(false);
      await tab.let(tester, const Duration(milliseconds: 300));
      tab.follow.setPlaying(true);
      await tab.let(tester, const Duration(milliseconds: 300));
    }
    expect(markedText(tester), isNull);
    await tab.untilMarked(tester);
    await tab.let(tester, const Duration(milliseconds: 3400));
    expect(markedText(tester), isNull);
    expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
    expect(tab.recogniser.requests, hasLength(1));
  });

  testWidgets('a text without punctuation: the lines around the word', (
    tester,
  ) async {
    final tab = await openListeningTab(tester);
    await _find(tester);
    final marked = markedText(tester)!;
    expect(marked, contains(tab.wordsOf(1, narratedBlock, 25, 30)));
    expect(marked.length, lessThanOrEqualTo(kMaxSentenceChars));
  });

  testWidgets('pressed again while it is marked: 3 seconds anew', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, sentences: true);
    await _find(tester);
    await tab.let(tester, const Duration(seconds: 1));
    tab.follow.setPlaying(true);
    // The second that play has to last, and the fade.
    await tab.let(tester, const Duration(milliseconds: 1400));
    await tab.untilMarked(tester);
    await tab.let(tester, const Duration(milliseconds: 2200));
    expect(markedText(tester), _heardSentence);
    await tab.let(tester, const Duration(milliseconds: 1200));
    expect(markedText(tester), isNull);
  });

  group('ends early with', () {
    final soon = readerHighlightFade + _tick * 2;

    testWidgets('a scroll by hand', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      await _find(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
      await tab.let(tester, soon);
      expect(markedText(tester), isNull);
    });

    testWidgets('a seek', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      await _find(tester);
      tab.follow.seekTo(listeningPositionMs + 60000);
      await tab.let(tester, soon);
      expect(markedText(tester), isNull);
    });

    testWidgets('another chapter', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      await _find(tester);
      tab.follow.audio(2);
      await tab.let(tester, soon);
      expect(markedText(tester), isNull);
    });

    testWidgets('leaving the tab, at once', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      await _find(tester);
      tab.follow.shownNotifier.value = false;
      await tester.pump();
      expect(markedText(tester), isNull);
      tab.follow.shownNotifier.value = true;
      expect(await _markedWithin(tester, const Duration(seconds: 2)), isFalse);
    });
  });

  group('nothing is marked', () {
    testWidgets('on opening', (tester) async {
      final tab = await openListeningTab(
        tester,
        sentences: true,
        at: listeningPositionMs,
      );
      expect(await tab.heard(tester, 1), hasLength(1));
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
    });

    testWidgets('when no place, or another chapter, is found', (tester) async {
      final tab = await openListeningTab(tester, sentences: true, audio: 5);
      tab.narrator = (_, _) => null;
      tab.follow.setPlaying(false);
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      tab
        ..narrator = ((_, _) => (6, estimatedBlock))
        // As far in its paragraph as before.
        ..follow.seekTo(listeningPositionMs + 64000)
        ..follow.setPlaying(true);
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(find.byKey(chapterSuggestionKey), findsOneWidget);
    });

    testWidgets('when the listener scrolled away meanwhile', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      tab.recogniser.answer = null;
      await tab.pause(tester);
      await tab.follow.userDrag(tester);
      tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(await tab.heard(tester, 1), hasLength(1));
      // The place is known now, and the text is still elsewhere.
      tab.follow.seekTo(listeningPositionMs + 1000);
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
      expectNoHighlight(tester);
    });

    testWidgets('while the cover is showing', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      await tab.pause(tester);
      tab.follow.shownNotifier.value = false;
      await tab.settle(tester);
      await tab.play(tester);
      await tab.pause(tester);
      tab.follow.shownNotifier.value = true;
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
    });

    testWidgets('while the switch is off', (tester) async {
      final tab = await openListeningTab(tester, sentences: true, on: false);
      tab.follow.setPlaying(false);
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
      tab.follow.setPlaying(true);
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
    });
  });

  testWidgets('reduced motion: no fade', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openListeningTab(tester, sentences: true);
    await _find(tester);
    expect(markStrength(tester), 1);
    var last = 1.0;
    for (var i = 0; i < 40 && last > 0; i++) {
      await listeningTab.let(tester, _tick);
      last = markStrength(tester);
      expect(last, anyOf(0, 1));
    }
    expect(last, 0);
  });

  testWidgets('the focus stays where it is', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    tab.focusContents(tester);
    await _find(tester);
    expect(tab.contentsHasFocus(tester), isTrue);
    await tab.let(tester, const Duration(seconds: 4));
    expect(markedText(tester), isNull);
    expect(tab.contentsHasFocus(tester), isTrue);
  });

  group('the position button, without listening', () {
    testWidgets('on: the paragraph, for 3 seconds; off: nothing', (
      tester,
    ) async {
      final tab = await openListeningTab(tester, sentences: true, on: false);
      expect(tab.following, isTrue);
      await tester.tap(find.byKey(followIndicatorKey));
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
      expect(tab.following, isFalse);
      // From elsewhere, in a chapter that is not laid out.
      await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
      await tab.settle(tester);
      await tester.tap(find.byKey(followIndicatorKey));
      await tab.untilMarked(tester);
      expect(markedText(tester), tab.paragraphOf(1, estimatedBlock));
      tab.expectBackAt(tester, 1, estimatedBlock);
      await tab.let(tester, const Duration(milliseconds: 2600));
      expect(markStrength(tester), 1);
      await tab.let(tester, const Duration(milliseconds: 800));
      expect(markedText(tester), isNull);
    });

    testWidgets('off again ends it', (tester) async {
      final tab = await openListeningTab(tester, sentences: true, on: false);
      await tester.tap(find.byKey(followIndicatorKey));
      await tab.settle(tester);
      await tester.tap(find.byKey(followIndicatorKey));
      await tab.untilMarked(tester);
      await tester.tap(find.byKey(followIndicatorKey));
      await tab.let(tester, readerHighlightFade + _tick * 2);
      expect(markedText(tester), isNull);
      expect(await _markedWithin(tester, const Duration(seconds: 2)), isFalse);
    });

    testWidgets('while the audio is paused too', (tester) async {
      final tab = await openListeningTab(tester, sentences: true, on: false);
      await tab.follow.userDrag(tester);
      tab.follow.setPlaying(false);
      await tab.settle(tester);
      await tester.tap(find.byKey(followIndicatorKey));
      await tab.untilMarked(tester);
      expect(markedText(tester), tab.paragraphOf(1, estimatedBlock));
    });
  });
}
