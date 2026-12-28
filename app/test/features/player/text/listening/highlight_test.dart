// When the text a tap went to is marked (locate-by-listening task 6.10). How
// it looks is in reader_highlight_test.dart.
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/auto_scroll_harness.dart';
import '../../../../support/listening_tab_harness.dart';
import '../../../../support/reader_highlight_checks.dart';
import '../../../../support/real_font_harness.dart';

const _tick = Duration(milliseconds: 100);

/// Lets time pass until something is marked; how long that took.
Future<Duration> _untilMarked(WidgetTester tester) async {
  var time = Duration.zero;
  while (markedText(tester) == null) {
    if (time > const Duration(seconds: 6)) fail('nothing was marked');
    await listeningTab.let(tester, _tick);
    time += _tick;
  }
  return time;
}

/// Lets [time] pass; whether anything was marked meanwhile.
Future<bool> _markedWithin(WidgetTester tester, Duration time) async {
  var marked = false;
  for (var t = Duration.zero; t < time; t += _tick) {
    await listeningTab.let(tester, _tick);
    marked |= markedText(tester) != null;
  }
  return marked;
}

/// Taps the ear and waits for the mark.
Future<void> _find(WidgetTester tester) async {
  await tester.tap(find.byKey(findMyPlaceKey));
  await _untilMarked(tester);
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
    testWidgets('the ear, text at $scale: the sentence that was heard, for 3 '
        'seconds from when the text is there', (tester) async {
      final tab = await openListeningTab(
        tester,
        sentences: true,
        textScale: scale,
      );
      tab.recogniser.answer = null;
      tab.follow.rig.said.clear();
      await tester.tap(find.byKey(findMyPlaceKey));
      expect(
        await _markedWithin(tester, const Duration(seconds: 3)),
        isFalse,
        reason: 'not at the estimate',
      );
      tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
      await _untilMarked(tester);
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
      expect(tab.follow.rig.said, [listeningNowLabel, placeFoundLabel]);
      expect(find.textContaining('Undo'), findsNothing);
    });
  }

  testWidgets('the ear after reading elsewhere: the text comes back first', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, sentences: true);
    await tab.follow.userDrag(tester);
    await tab.follow.controller.jumpTo(const TextLocation(chapterIndex: 4));
    await tab.settle(tester);
    await _find(tester);
    expect(markedText(tester), _heardSentence);
    _expectOnPage(tester);
    tab.expectBackAt(tester, 1, narratedBlock);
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

  testWidgets('a second tap starts anew', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    await _find(tester);
    await tab.let(tester, const Duration(seconds: 2));
    await tester.tap(find.byKey(findMyPlaceKey));
    await tab.let(tester, readerHighlightFade + _tick);
    await _untilMarked(tester);
    await tab.let(tester, const Duration(milliseconds: 2500));
    expect(markedText(tester), _heardSentence);
    await tab.let(tester, const Duration(milliseconds: 900));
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

  testWidgets('playing and pausing do not end it', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    await _find(tester);
    tab.follow.setPlaying(false);
    await tab.let(tester, const Duration(seconds: 1));
    expect(markedText(tester), _heardSentence);
    tab.follow.setPlaying(true);
    await tab.let(tester, const Duration(seconds: 1));
    expect(markedText(tester), _heardSentence);
  });

  group('nothing is marked', () {
    testWidgets('when Golpo finds the place by itself', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      tab.follow.setPlaying(false);
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(tab.ear(tester).state, EarState.found);
      expect(
        tab.markerAt,
        tab.follow.global(1, narratedBlock),
        reason: 'the text did go there',
      );
      expectNoHighlight(tester);
    });

    testWidgets('on opening', (tester) async {
      final tab = await openListeningTab(
        tester,
        sentences: true,
        at: listeningPositionMs,
      );
      expect(tab.ear(tester).state, EarState.found);
      expect(await _markedWithin(tester, const Duration(seconds: 3)), isFalse);
    });

    testWidgets('when no place, or another chapter, is found', (tester) async {
      final tab = await openListeningTab(tester, sentences: true, audio: 5);
      tab.narrator = (_, _) => null;
      await tester.tap(find.byKey(findMyPlaceKey));
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(tab.ear(tester).state, EarState.notFound);
      tab.narrator = (_, _) => (6, estimatedBlock);
      await tester.tap(find.byKey(findMyPlaceKey));
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(find.byKey(chapterSuggestionKey), findsOneWidget);
    });

    testWidgets('when the listener scrolled away meanwhile', (tester) async {
      final tab = await openListeningTab(tester, sentences: true);
      tab.recogniser.answer = null;
      await tab.tap(tester, findMyPlaceKey);
      await tab.follow.userDrag(tester);
      tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
      expect(await _markedWithin(tester, const Duration(seconds: 5)), isFalse);
      expect(tab.ear(tester).state, EarState.found);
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

  testWidgets('the focus stays on the ear', (tester) async {
    final tab = await openListeningTab(tester, sentences: true);
    bool focused() =>
        Focus.of(tester.element(find.byType(EarIcon))).hasPrimaryFocus;
    for (var i = 0; i < 30 && !focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _untilMarked(tester);
    expect(focused(), isTrue);
    await tab.let(tester, const Duration(seconds: 4));
    expect(markedText(tester), isNull);
    expect(focused(), isTrue);
  });

  group('the position button, without an ear', () {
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
      await _untilMarked(tester);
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
      await _untilMarked(tester);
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
      await _untilMarked(tester);
      expect(markedText(tester), tab.paragraphOf(1, estimatedBlock));
    });
  });
}
