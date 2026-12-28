// Auto-scroll and the margin marker of the Text tab (add-companion-texts task
// 3.21): the reader follows the estimated paragraph with smooth, infrequent
// scrolls, the marker sits beside it, the user's hand always wins, and the
// "Estimated position" toggle, Cover and back, rotation and reduced motion
// behave as the spec says. Time is fake; the audio is scripted.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/auto_scroll_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/auto_scroll/text_auto_scroll.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart'
    show readerGutterKey;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/auto_scroll_harness.dart';
import 'reader_fixtures.dart' show plainChapters;

void main() {
  group('the marker', () {
    testWidgets('sits in the gutter beside the estimated paragraph and the '
        'text is not touched', (tester) async {
      final r = await openAutoScroll(tester);
      expect(r.title(tester), 'Title 1');
      final rect = r.markerRect(tester);
      expect(rect, isNotNull);
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
      // In the gutter of the row, not over the text.
      final gutter = tester.getRect(
        find.byKey(readerGutterKey(r.markerBlock(tester)!)),
      );
      expect(gutter.width, readerGutterWidth);
      expect(rect!.left, greaterThanOrEqualTo(gutter.left));
      expect(rect.right, lessThanOrEqualTo(gutter.right));
      expectNoHighlight(tester);
    });

    testWidgets('is outside the semantics tree', (tester) async {
      final handle = tester.ensureSemantics();
      final r = await openAutoScroll(tester);
      expect(find.byKey(readerMarkerKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(readerMarkerKey),
          matching: find.byType(Semantics),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(readerMarkerKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      expect(r.markerRect(tester), isNotNull);
      handle.dispose();
    });

    testWidgets('moves with the audio without the text being rebuilt', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      final before = r.markerFraction(tester)!;
      final loads = r.source.loads.length;
      await r.tick(tester, 20);
      final after = r.markerFraction(tester)!;
      expect(after, greaterThan(before));
      expect(r.source.loads.length, loads);
    });

    testWidgets('keeps tracking the estimate after the user took over', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.userDrag(tester, dy: -30);
      expect(r.indicatorText(tester), 'Estimated position, off');
      final before = r.markerFraction(tester);
      expect(before, isNotNull, reason: 'still in view');
      await r.tick(tester, 20);
      final after = r.markerFraction(tester);
      expect(after, isNotNull);
      expect(after, isNot(closeTo(before!, 0.001)));
    });

    testWidgets('is not drawn when the estimated paragraph is out of view', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.userDrag(tester, dy: -1500);
      await r.settle(tester);
      expect(r.markerRect(tester), isNull);
      expect(r.indicatorText(tester), 'Estimated position, off');
    });

    testWidgets('is not drawn in an unmatched chapter', (tester) async {
      final r = await openAutoScroll(tester, matches: [0, null, 2, 3, 4, 5]);
      expect(r.markerRect(tester), isNull);
      expect(find.byKey(passingMessageKey), findsOneWidget);
      final start = r.offset(tester);
      await r.tick(tester, 90);
      expect(r.offset(tester), start);
      expect(r.markerRect(tester), isNull);
    });

    testWidgets('stays at the last estimated paragraph when playback pauses', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.play(tester, const Duration(seconds: 10));
      final at = r.markerBlock(tester);
      r.setPlaying(false);
      await tester.pump();
      final y = r.markerFraction(tester);
      await r.tick(tester, 30);
      expect(r.markerBlock(tester), at);
      // A pixel or two at most, to the reported position.
      expect(r.markerFraction(tester), closeTo(y!, 0.004));
    });

    testWidgets('follows a seek at once, even while paused', (tester) async {
      final r = await openAutoScroll(tester, playing: false);
      await r.tick(tester, 3);
      r.seekTo(20 * 60 * 1000);
      await r.tick(tester, 3);
      await r.settle(tester);
      expect(r.markerBlock(tester), r.global(1, 19));
    });
  });

  group('the bar', () {
    /// Half way through paragraph 6 of about ten lines, a minute each.
    Future<FollowRig> open(WidgetTester tester, {bool playing = true}) async {
      final r = await openAutoScroll(
        tester,
        positionMs: 5 * 60 * 1000 + 30 * 1000,
        playing: playing,
        texts: tallChapters(),
      );
      await r.play(tester, const Duration(seconds: 3));
      return r;
    }

    /// Where the bar belongs for the audio as it is.
    double wanted(WidgetTester tester, FollowRig r) => readerMarkerEnd(
      r.positionMs / 60000 % 1,
      r.textRect(tester, r.global(1, 5)).height,
    );

    /// The place is corrected to [fraction] of the same paragraph.
    void correct(FollowRig r, double fraction) {
      final at = r.controller.markerListenable.value!;
      r.controller.setMarker(
        ReaderMarker(chapter: at.chapter, block: at.block, fraction: fraction),
      );
    }

    /// The length in each of the next frames, 50 ms apart.
    Future<List<double>> lengths(
      WidgetTester tester,
      FollowRig r,
      int n,
    ) async {
      final way = <double>[];
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        way.add(r.markerLength(tester));
      }
      return way;
    }

    testWidgets('is at the place at every moment, without jumps', (
      tester,
    ) async {
      final r = await open(tester);
      final height = r.textRect(tester, r.global(1, 5)).height;
      expect(height, greaterThan(200));
      var before = r.markerLength(tester);
      for (var i = 0; i < 100; i++) {
        await r.play(tester, const Duration(milliseconds: 100));
        final now = r.markerLength(tester);
        expect(now, greaterThanOrEqualTo(before));
        expect(now - before, lessThan(height / 60));
        // Within half a second of reading.
        expect(now, closeTo(wanted(tester, r), height / 120));
        before = now;
      }
    });

    testWidgets('draws few frames, the marker only, and none on pause', (
      tester,
    ) async {
      final r = await open(tester);
      final layer = tester.renderObject(find.byKey(readerMarkerKey));
      expect(layer.isRepaintBoundary || layer.parent!.isRepaintBoundary, true);
      // A minute for the block: about four points a second.
      var frames = 0;
      tester.binding.addPersistentFrameCallback((_) => frames++);
      Future<void> watch(int seconds) async {
        frames = 0;
        for (var i = 0; i < seconds * 100; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }

      await watch(1);
      expect(frames, inInclusiveRange(1, 25));
      // No new position arrives: it does not go on by itself.
      await watch(3);
      await watch(5);
      expect(frames, 0);
      await r.play(tester, const Duration(seconds: 2));
      r.setPlaying(false);
      await watch(3);
      await watch(5);
      expect(frames, 0);
      expect(r.markerLength(tester), closeTo(wanted(tester, r), 3));
    });

    testWidgets('stands still while the audio waits for data, the tab is '
        'hidden or the app is away', (tester) async {
      final r = await open(tester);
      final marker = r.controller.markerListenable;
      expect(marker.value!.perSecond, closeTo(1 / 60, 1e-9));
      // Playing, but the position does not move.
      await r.tick(tester, 2, stepMs: 0);
      expect(marker.value!.perSecond, 0);
      await r.play(tester, const Duration(seconds: 2));
      expect(marker.value!.perSecond, greaterThan(0));
      r.shownNotifier.value = false;
      await tester.pump();
      expect(marker.value!.perSecond, 0);
      r.shownNotifier.value = true;
      await r.play(tester, const Duration(seconds: 2));
      expect(marker.value!.perSecond, greaterThan(0));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(marker.value!.perSecond, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(marker.value!.perSecond, greaterThan(0));
    });

    testWidgets('a corrected place further down: the end glides there', (
      tester,
    ) async {
      final r = await open(tester, playing: false);
      final height = r.textRect(tester, r.global(1, 5)).height;
      final before = r.markerLength(tester);
      correct(r, 0.9);
      final way = await lengths(tester, r, 12);
      expect(way.first, lessThan(before + height * 0.2));
      for (var i = 1; i < way.length; i++) {
        expect(way[i], greaterThanOrEqualTo(way[i - 1]));
      }
      expect(way.last, closeTo(readerMarkerEnd(0.9, height), 0.01));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a corrected place further up: it gets shorter once, much '
        'faster than anyone reads', (tester) async {
      final r = await open(tester, playing: false);
      final height = r.textRect(tester, r.global(1, 5)).height;
      final before = r.markerLength(tester);
      correct(r, 0.1);
      final way = await lengths(tester, r, 12);
      expect(way.first, greaterThan(before - height * 0.2));
      for (var i = 1; i < way.length; i++) {
        expect(way[i], lessThanOrEqualTo(way[i - 1]));
      }
      expect(way.last, closeTo(readerMarkerEnd(0.1, height), 0.01));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a position reported a little late never pulls it back', (
      tester,
    ) async {
      final r = await open(tester);
      var before = r.markerLength(tester);
      for (var i = 0; i < 40; i++) {
        // Every report is up to half a second behind the last.
        r.seekTo(r.positionMs + (i.isEven ? 700 : -500));
        await r.play(tester, const Duration(milliseconds: 100));
        final now = r.markerLength(tester);
        expect(now, greaterThanOrEqualTo(before));
        before = now;
      }
    });

    testWidgets('a seek inside the paragraph places it at once', (
      tester,
    ) async {
      for (final to in [10, 50]) {
        final r = await open(tester);
        r.seekTo((5 * 60 + to) * 1000);
        await tester.pump();
        expect(r.markerLength(tester), closeTo(wanted(tester, r), 0.01));
      }
    });

    testWidgets('with reduced motion it moves once a second and glides '
        'nowhere', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final r = await open(tester);
      final seen = <double>{};
      for (var i = 0; i < 50; i++) {
        await r.play(tester, const Duration(milliseconds: 100));
        seen.add(r.markerLength(tester));
      }
      expect(seen.length, inInclusiveRange(4, 6));
      r.setPlaying(false);
      await tester.pump();
      correct(r, 0.9);
      await tester.pump();
      final height = r.textRect(tester, r.global(1, 5)).height;
      expect(
        r.markerLength(tester),
        closeTo(readerMarkerEnd(0.9, height), 0.01),
      );
    });

    testWidgets('a corrected place out of view in a long paragraph is brought '
        'into view, up as well as down', (tester) async {
      final r = await openAutoScroll(
        tester,
        positionMs: 20 * 60 * 1000,
        playing: false,
        texts: longParagraphChapters(),
      );
      for (final minute in [5, 30, 4]) {
        r.seekTo(minute * 60 * 1000);
        await r.tick(tester, 4);
        expect(r.markerBlock(tester), r.global(1, 1));
        expect(r.markerFraction(tester), closeTo(0.3, 0.02));
      }
    });
  });

  group('following', () {
    testWidgets('the first landing is at the estimated paragraph, near the '
        'upper third', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.settle(tester);
      expect(r.title(tester), 'Title 1');
      expect(r.markerFraction(tester), closeTo(0.3, 0.12));
      expect(r.indicatorText(tester), 'Estimated position, on');
    });

    testWidgets('does not scroll while the paragraph stays in the zone', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      final start = r.offset(tester);
      await r.tick(tester, 25);
      expect(r.offset(tester), start);
    });

    testWidgets('scrolls once, with an ease, when the paragraph leaves the '
        'zone, and puts it near the upper third', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      final start = r.scrollsSoFar;
      await r.tick(tester, 100);
      expect(r.scrollsSoFar, start + 1);
      expect(r.markerFraction(tester), inInclusiveRange(0.15, 0.65));
    });

    testWidgets('scrolls at most once in 2 seconds', (tester) async {
      final r = await openAutoScroll(tester);
      // Fast forward: the audio plays 30 s of audio per second.
      for (var i = 0; i < 40; i++) {
        r.seekTo(r.positionMs + 30000);
        await r.tick(tester, 1);
      }
      final moved = <int>[
        for (var i = 1; i < r.offsets.length; i++)
          if ((r.offsets[i] - r.offsets[i - 1]).abs() > 0.5) i,
      ];
      expect(moved, isNotEmpty);
      for (var i = 1; i < moved.length; i++) {
        // An animated scroll shows in two ticks; a new one starts 2 s later.
        expect(moved[i] - moved[i - 1], anyOf(1, greaterThanOrEqualTo(2)));
      }
      expect(moved.length, lessThan(30));
    });

    testWidgets('a tiny backward seek does not scroll', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 40);
      final at = r.offset(tester);
      r.seekTo(r.positionMs - 5000);
      await r.tick(tester, 6);
      expect(r.offset(tester), at);
    });

    testWidgets('a large seek lands at the estimate', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      r.seekTo(30 * 60 * 1000);
      await r.tick(tester, 3);
      await r.settle(tester);
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
      expect(r.markerFraction(tester), closeTo(0.3, 0.15));
      expect(r.controller.residentChapters.length, lessThanOrEqualTo(2));
    });

    testWidgets('a large backward seek lands too', (tester) async {
      final r = await openAutoScroll(tester, positionMs: 30 * 60 * 1000);
      await r.tick(tester, 3);
      r.seekTo(2 * 60 * 1000);
      await r.tick(tester, 3);
      await r.settle(tester);
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
    });

    testWidgets('the audio entering the next chapter moves the reader there '
        'once', (tester) async {
      final r = await openAutoScroll(tester, positionMs: 39 * 60 * 1000);
      await r.tick(tester, 3);
      r.audio(2);
      await r.tick(tester, 2);
      await r.settle(tester);
      await r.tick(tester, 4);
      expect(r.title(tester), 'Title 2');
      expect(r.markerBlock(tester), isNotNull);
    });
  });

  group('the user', () {
    testWidgets('a drag turns following off and nothing moves after, even '
        'when the audio changes chapter', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.userDrag(tester);
      expect(r.indicatorText(tester), 'Estimated position, off');
      final at = r.offset(tester);
      await r.tick(tester, 90);
      expect(r.offset(tester), at);
      r.audio(2);
      await r.tick(tester, 5);
      await r.settle(tester);
      expect(r.offset(tester), at);
      expect(r.title(tester), 'Title 1');
      expect(r.indicatorText(tester), 'Estimated position, off');
    });

    testWidgets('a drag during an automatic scroll takes over at once', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      r.seekTo(r.positionMs + 90 * 1000);
      // The sample fires and the scroll starts, then the finger lands.
      await tester.pump(const Duration(seconds: 1));
      r.clock += const Duration(seconds: 1);
      await tester.pump(const Duration(milliseconds: 100));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(CustomScrollView)),
      );
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.up();
      await r.settle(tester);
      expect(r.indicatorText(tester), 'Estimated position, off');
      final at = r.offset(tester);
      await r.tick(tester, 10);
      expect(r.offset(tester), at);
    });

    testWidgets('tapping the indicator while free follows again with one '
        'landing', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.userDrag(tester, dy: -900);
      await r.tick(tester, 4);
      expect(r.markerRect(tester), isNull);
      await r.tapIndicator(tester);
      expect(r.indicatorText(tester), 'Estimated position, on');
      expect(r.markerFraction(tester), closeTo(0.3, 0.15));
      final at = r.offset(tester);
      await r.tick(tester, 3);
      expect(r.offset(tester), closeTo(at, 1), reason: 'one landing only');
    });

    testWidgets('tapping the indicator while following turns it off', (
      tester,
    ) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.tapIndicator(tester);
      expect(r.indicatorText(tester), 'Estimated position, off');
      final at = r.offset(tester);
      await r.tick(tester, 90);
      expect(r.offset(tester), at);
      expect(r.markerRect(tester), isNotNull);
    });

    testWidgets('switching to Cover and back follows again', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.userDrag(tester, dy: -900);
      expect(r.indicatorText(tester), 'Estimated position, off');
      r.shownNotifier.value = false;
      await tester.pump();
      r.seekTo(10 * 60 * 1000);
      await r.tick(tester, 5);
      r.shownNotifier.value = true;
      await r.settle(tester);
      await r.tick(tester, 3);
      expect(r.indicatorText(tester), 'Estimated position, on');
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
      expect(r.markerFraction(tester), closeTo(0.3, 0.15));
    });

    testWidgets('"Listen from this chapter": the text waits for the audio and '
        'does not go to where the audio comes from (TXT-501)', (tester) async {
      final r = await openAutoScroll(tester);
      await r.readChapter(tester, 4);
      final there = r.offset(tester);
      // The real player takes a while; the old position goes on meanwhile.
      final seek = Completer<void>();
      r.engine.seekTakes = seek.future;
      await tester.tap(find.byKey(listenFromChapterKey));
      await r.tick(tester, 4);
      expect(r.engine.chapterSeeks, [4]);
      expect(r.audioChapter, 1);
      expect(r.title(tester), 'Title 4');
      expect(r.offset(tester), there);
      seek.complete();
      await r.settle(tester);
      await r.tick(tester, 2);
      expect(r.audioChapter, 4);
      expect(r.title(tester), 'Title 4');
      expect(r.markerBlock(tester), r.global(4, r.estimatedBlock));
      expect(r.indicatorText(tester), 'Estimated position, on');
      // Following goes on from there.
      r.seekTo(30 * 60 * 1000);
      await r.tick(tester, 4);
      expect(r.markerFraction(tester), closeTo(0.3, 0.15));
    });

    testWidgets('"Listen from this chapter" that fails: the text follows the '
        'audio where it still is', (tester) async {
      final r = await openAutoScroll(tester);
      await r.readChapter(tester, 4);
      final seek = Completer<void>();
      r.engine.seekTakes = seek.future;
      await tester.tap(find.byKey(listenFromChapterKey));
      await r.tick(tester, 2);
      seek.completeError(StateError('no player'));
      await r.settle(tester);
      await r.tick(tester, 3);
      expect(r.audioChapter, 1);
      expect(r.title(tester), 'Title 1');
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
    });

    testWidgets('the saved place is not scrolled away from', (tester) async {
      final r = FollowRig(estimates: true, audio: 1);
      r.rig.positions
        ..restoredAt = const TextLocation(chapterIndex: 1, blockIndex: 20)
        ..freeMark = true;
      await r.pump(tester);
      await r.settle(tester);
      expect(r.top!.blockIndex, inInclusiveRange(19, 20));
      final at = r.offset(tester);
      await r.tick(tester, 30);
      expect(r.offset(tester), at);
      expect(r.indicatorText(tester), 'Estimated position, on');
    });
  });

  group('boundaries', () {
    testWidgets('a very short chapter shows its start and never scrolls', (
      tester,
    ) async {
      final r = FollowRig(
        estimates: true,
        audio: 1,
        durationMs: 20000,
        positionMs: 4000,
      );
      await r.pump(tester);
      await r.settle(tester);
      expect(r.title(tester), 'Title 1');
      expect(r.top!.chapterIndex, 1);
      expect(r.top!.blockIndex, 0);
      final at = r.offset(tester);
      await r.tick(tester, 12);
      expect(r.offset(tester), at);
      expect(r.markerBlock(tester), r.global(1, 0));
    });

    testWidgets('a hidden tab neither samples nor moves', (tester) async {
      final r = await openAutoScroll(tester, positionMs: 5 * 60 * 1000);
      await r.tick(tester, 3);
      r.shownNotifier.value = false;
      await tester.pump();
      final marker = r.controller.markerListenable.value;
      final at = r.offset(tester);
      r.seekTo(25 * 60 * 1000);
      await r.tick(tester, 30);
      expect(r.controller.markerListenable.value, marker);
      expect(r.offset(tester), at);
    });

    testWidgets('a paused player with a still position stops the timer', (
      tester,
    ) async {
      final r = await openAutoScroll(tester, playing: false);
      await r.tick(tester, 5);
      // No pending timer is left behind: the binding says so at the end.
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('the estimate does not change with the text size', (
      tester,
    ) async {
      final r = FollowRig(estimates: true, audio: 1, textScale: 2);
      await r.pump(tester);
      await r.settle(tester);
      await r.tick(tester, 3);
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
    });
  });

  group('rotation and size', () {
    testWidgets('rotating mid-follow keeps the state and lands no second '
        'time', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 5);
      final opens = r.rig.opens;
      tester.view.physicalSize = const Size(640, 360);
      await r.settle(tester);
      await r.tick(tester, 3);
      expect(r.rig.opens, opens, reason: 'the reader is not opened again');
      expect(r.indicatorText(tester), 'Estimated position, on');
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
      final at = r.offset(tester);
      await r.tick(tester, 3);
      expect(r.offset(tester), closeTo(at, 1));
    });

    testWidgets('in landscape it follows as in portrait', (tester) async {
      final r = await openAutoScroll(tester, size: const Size(640, 360));
      await r.tick(tester, 3);
      expect(r.markerRect(tester), isNotNull);
      final start = r.scrollsSoFar;
      await r.tick(tester, 120);
      expect(r.scrollsSoFar, greaterThan(start));
      expect(r.markerRect(tester), isNotNull);
      expect(r.markerFraction(tester), inInclusiveRange(0.0, 1.0));
    });

    testWidgets('the smallest slot still follows', (tester) async {
      final r = await openAutoScroll(tester, size: const Size(360, 300));
      await r.tick(tester, 3);
      expect(tester.takeException(), isNull);
      expect(r.markerRect(tester), isNotNull);
    });
  });

  group('reduced motion', () {
    testWidgets('moves without an animation, with the same dead band', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      final start = r.offset(tester);
      await r.tick(tester, 25);
      expect(r.offset(tester), start, reason: 'the same dead band');
      // The jump happens in the very frame of the sample.
      var jumpedAt = -1;
      for (var i = 0; i < 90 && jumpedAt < 0; i++) {
        final before = r.offset(tester);
        await r.tick(tester, 1);
        if ((r.offset(tester) - before).abs() > 0.5) jumpedAt = i;
      }
      expect(jumpedAt, greaterThanOrEqualTo(0));
      // Nothing is animating after that one frame.
      final settled = r.offset(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(r.offset(tester), settled);
    });
  });

  group('the toggle', () {
    testWidgets('says Estimated position with On and Off', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 2);
      expect(r.indicatorText(tester), 'Estimated position, on');
      await r.userDrag(tester);
      expect(r.indicatorText(tester), 'Estimated position, off');
    });

    testWidgets('offers a screen reader action that goes to the estimate and '
        'moves no focus by itself', (tester) async {
      final handle = tester.ensureSemantics();
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      await r.userDrag(tester, dy: -900);
      final node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'Estimated position, off');
      final data = node.getSemanticsData();
      final actions = data.customSemanticsActionIds ?? const <int>[];
      expect([
        for (final id in actions) CustomSemanticsAction.getAction(id)?.label,
      ], contains(followGoToEstimateLabel));
      // Ticks announce nothing and move no focus.
      final said = r.rig.said.length;
      await r.tick(tester, 10);
      expect(r.rig.said.length, said);
      tester.semantics.performAction(
        find.semantics.byLabel('Estimated position, off'),
        SemanticsAction.customAction,
        args: CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: followGoToEstimateLabel),
        ),
      );
      await r.settle(tester);
      expect(r.indicatorText(tester), 'Estimated position, on');
      expect(r.markerRect(tester), isNotNull);
      handle.dispose();
    });
  });

  group('app lifecycle', () {
    testWidgets('nothing moves while the app is in the background and it '
        'catches up when it is back', (tester) async {
      final r = await openAutoScroll(tester);
      await r.tick(tester, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final marker = r.controller.markerListenable.value;
      final at = r.offset(tester);
      r.seekTo(25 * 60 * 1000);
      await r.tick(tester, 20);
      expect(r.controller.markerListenable.value, marker);
      expect(r.offset(tester), at);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await r.tick(tester, 3);
      await r.settle(tester);
      expect(r.markerBlock(tester), r.global(1, r.estimatedBlock));
    });
  });

  group('the sampler', () {
    // The controller on its own, on fakes: when its timer runs.
    late _FakeReader reader;
    late TextFollowController follow;
    late TextAutoScroll auto;
    late int playbackMs;
    var clock = Duration.zero;

    Future<void> open(WidgetTester tester, {bool playing = true}) async {
      reader = _FakeReader();
      follow = TextFollowController()
        ..bookChanged('b')
        ..matchesChanged(const FollowMatches([0, 1]))
        ..audioChapterChanged(1);
      follow.commands.listen((jump) => follow.jumpSettled(jump.id));
      final builder = WordIndexBuilder(chapterCount: 2);
      for (final c in plainChapters(2, 20)) {
        builder.addChapter(c);
      }
      final index = builder.finish(1);
      auto = TextAutoScroll(
        bookId: 'b',
        follow: follow,
        reader: reader,
        watcher:
            ({
              required bookId,
              required audioChapter,
              required index,
              required origin,
              required durationMs,
              required textChapter,
            }) => Stream.value(
              buildChapterEstimate(
                index: index,
                origin: origin,
                durationMs: durationMs,
                textChapter: textChapter,
              ),
            ),
        now: () => clock,
        reducedMotion: () => false,
      );
      addTearDown(auto.dispose);
      playbackMs = 10000;
      auto
        ..indexReady(index)
        ..playbackChanged(_playback(playbackMs, playing: playing));
      follow.textOpened();
      auto.shown = true;
      await tester.pump();
    }

    testWidgets('has no timer while the tab is hidden or the app is in the '
        'background', (tester) async {
      await open(tester);
      expect(auto.timerRunning, isTrue);
      auto.shown = false;
      expect(auto.timerRunning, isFalse);
      auto.playbackChanged(_playback(playbackMs += 1000));
      expect(auto.timerRunning, isFalse);
      auto.shown = true;
      expect(auto.timerRunning, isTrue);
      auto.resumed = false;
      expect(auto.timerRunning, isFalse);
      auto.resumed = true;
      expect(auto.timerRunning, isTrue);
      auto.dispose();
      expect(auto.timerRunning, isFalse);
    });

    testWidgets('stops when playback is paused and the position does not '
        'change, and starts again on a seek', (tester) async {
      await open(tester, playing: false);
      expect(auto.timerRunning, isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(auto.timerRunning, isFalse);
      final before = auto.samples;
      await tester.pump(const Duration(seconds: 5));
      expect(auto.samples, before, reason: 'no sampling at all');
      auto.playbackChanged(_playback(playbackMs += 90000, playing: false));
      expect(auto.timerRunning, isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(auto.samples, greaterThan(before));
      expect(auto.timerRunning, isFalse);
    });

    testWidgets('samples once a second while playing', (tester) async {
      await open(tester);
      final before = auto.samples;
      for (var i = 0; i < 10; i++) {
        playbackMs += 1000;
        clock += const Duration(seconds: 1);
        auto.playbackChanged(_playback(playbackMs));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(auto.samples - before, inInclusiveRange(10, 11));
    });
  });

  group('a corrected place while the audio stands still', () {
    // Nothing moves then but the estimate, so nobody else asks the policy
    // again: the text must get to the new place whatever the moment.
    late _ScrollingReader reader;
    late TextAutoScroll auto;
    late StreamController<ChapterEstimate> estimates;
    late WordIndex index;
    var clock = Duration.zero;
    const spokenAt = 12 * 60 * 1000;

    /// The estimate with the narrator in [block] at [spokenAt], or without a
    /// correction.
    ChapterEstimate estimate([int? block]) {
      ChapterEstimate build(List<TextCorrectionPoint> points) =>
          buildChapterEstimate(
            index: index,
            origin: AudioChapterOrigin.metadata,
            durationMs: 20 * 60 * 1000,
            textChapter: 1,
            points: points,
          );
      final plain = build(const []);
      if (block == null) return plain;
      return build([
        TextCorrectionPoint(
          bookId: 'b',
          audioChapterId: '1',
          audioMs: spokenAt,
          textBlock: block,
          wordOffset: plain.firstWordOfBlock(1, block),
          createdAt: DateTime.utc(2026),
        ),
      ]);
    }

    Future<void> pass(WidgetTester tester, int ms) async {
      for (var i = 0; i < ms; i += 50) {
        clock += const Duration(milliseconds: 50);
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// The text follows, the audio goes forward out of view and is paused:
    /// the text scrolls after it.
    Future<void> pausedAfterAScroll(WidgetTester tester) async {
      reader = _ScrollingReader();
      final follow = TextFollowController()
        ..bookChanged('b')
        ..matchesChanged(const FollowMatches([0, 1]))
        ..audioChapterChanged(1);
      follow.commands.listen((jump) => follow.jumpSettled(jump.id));
      final builder = WordIndexBuilder(chapterCount: 2);
      plainChapters(2, 20).forEach(builder.addChapter);
      index = builder.finish(1);
      final stream = StreamController<ChapterEstimate>();
      addTearDown(stream.close);
      estimates = stream;
      auto =
          TextAutoScroll(
              bookId: 'b',
              follow: follow,
              reader: reader,
              watcher: ({
                required bookId,
                required audioChapter,
                required index,
                required origin,
                required durationMs,
                required textChapter,
              }) => estimates.stream,
              now: () => clock,
              reducedMotion: () => false,
            )
            ..indexReady(index)
            ..playbackChanged(_playback(60000));
      follow.textOpened();
      auto.shown = true;
      estimates.add(estimate());
      await pass(tester, 5000);
      auto.playbackChanged(_playback(spokenAt, playing: false));
    }

    /// The moments, in milliseconds after the pause, at which [correct] leaves
    /// the text away from [block].
    Future<List<int>> lost(
      WidgetTester tester,
      Future<void> Function() correct, {
      int? block,
    }) async {
      final lost = <int>[];
      for (var at = 0; at <= 5000; at += 50) {
        await pausedAfterAScroll(tester);
        await pass(tester, at);
        await correct();
        await pass(tester, 5000);
        final want = estimate(block).at(spokenAt)!.block;
        if (reader.marker?.block != want || !reader.shows(want)) lost.add(at);
        expect(auto.timerRunning, isFalse, reason: 'it rests afterwards');
        auto.dispose();
      }
      return lost;
    }

    testWidgets('a place found after a pause', (tester) async {
      expect(
        await lost(tester, () async => estimates.add(estimate(2)), block: 2),
        isEmpty,
      );
    });

    testWidgets('Undo, at any moment after the place was found', (
      tester,
    ) async {
      for (final wait in [0, 200, 450, 1000, 1500, 2000]) {
        expect(
          await lost(tester, () async {
            estimates.add(estimate(2));
            await pass(tester, wait);
            estimates.add(estimate());
          }),
          isEmpty,
          reason: 'Undo after $wait ms',
        );
      }
    });

    testWidgets('"Find my place"', (tester) async {
      for (final wait in [0, 100]) {
        expect(
          await lost(tester, () async {
            estimates.add(estimate(2));
            await pass(tester, wait);
            auto.landAfterCorrection();
          }, block: 2),
          isEmpty,
          reason: 'the estimate is $wait ms ahead',
        );
        expect(
          await lost(tester, () async {
            auto.landAfterCorrection();
            await pass(tester, wait);
            estimates.add(estimate(2));
          }, block: 2),
          isEmpty,
          reason: 'the estimate is $wait ms behind',
        );
      }
    });

    testWidgets('"I\'m hearing this"', (tester) async {
      for (final wait in [0, 100]) {
        expect(
          await lost(tester, () async {
            estimates.add(estimate(2));
            await pass(tester, wait);
            auto.refollowed();
          }, block: 2),
          isEmpty,
          reason: 'the estimate is $wait ms ahead',
        );
        expect(
          await lost(tester, () async {
            auto.refollowed();
            await pass(tester, wait);
            estimates.add(estimate(2));
          }, block: 2),
          isEmpty,
          reason: 'the estimate is $wait ms behind',
        );
      }
    });
  });

  group('right to left', () {
    test('the marker mirrors into the end gutter of the row', () {
      const size = Size(300, 200);
      ReaderMarkerPainter painter(double place, {bool rtl = false}) =>
          ReaderMarkerPainter(
            place: AlwaysStoppedAnimation(place),
            textTop: 20,
            color: const Color(0xFF000000),
            rtl: rtl,
          );
      final ltr = painter(0.5).markRect(size);
      final rtl = painter(0.5, rtl: true).markRect(size);
      // As far from the letters as from the edge, on either side.
      expect(ltr.left, readerGutterWidth - ltr.right);
      expect(ltr.width, readerMarkerWidth);
      expect(size.width - rtl.right, ltr.left);
      expect((rtl.top, rtl.bottom), (ltr.top, ltr.bottom));
      // From the top of the text; never shorter than it can be seen, and never
      // past the end of the block.
      expect(ltr.top, 20);
      expect(painter(0).markRect(size).height, readerMarkerMinLength);
      expect(painter(1).markRect(size).bottom, size.height);
      expect(
        painter(1).markRect(const Size(300, 21)).height,
        readerMarkerMinLength,
        reason: 'beside a line',
      );
      expect(painter(0.5).endRect(size).bottom, ltr.bottom);
      expect(painter(0.5).endRect(size).height, readerMarkerMinLength);
    });
  });

  group('goldens', () {
    for (final (name, size) in [
      ('portrait', const Size(360, 640)),
      ('landscape', const Size(640, 360)),
    ]) {
      testWidgets('golden: following, $name', (tester) async {
        final r = await openAutoScroll(tester, size: size);
        await r.tick(tester, 4);
        await r.settle(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/auto_scroll_$name.png'),
        );
      }, tags: ['golden']);
    }

    testWidgets('golden: following, reduced motion', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final r = await openAutoScroll(tester);
      await r.tick(tester, 70);
      await r.settle(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/auto_scroll_reduced_motion.png'),
      );
    }, tags: ['golden']);
  });
}

AutoScrollPlayback _playback(int ms, {bool playing = true}) =>
    AutoScrollPlayback(
      audioChapter: 1,
      positionMs: ms,
      durationMs: 20 * 60 * 1000,
      origin: AudioChapterOrigin.metadata,
      playing: playing,
    );

/// A reader that shows three blocks and takes its time to scroll.
final class _ScrollingReader implements ReaderPlacer {
  int _at = 0;
  ReaderMarker? marker;

  bool shows(int block) => (block - _at).abs() <= 1;

  @override
  bool get isReady => true;

  @override
  ViewportFacts viewportFacts(int chapter, int block, double fraction) =>
      shows(block)
      ? ViewportFacts(
          markerFraction: 0.3 + (block - _at) * 0.3,
          blockInView: true,
        )
      : const ViewportFacts.notLaidOut();

  @override
  Future<ReaderPlacement> placeAt({
    required int chapter,
    required int block,
    required double fraction,
    required double anchor,
    required bool animated,
    Duration duration = Duration.zero,
  }) async {
    await Future<void>.delayed(duration);
    _at = block;
    return ReaderPlacement.finished;
  }

  @override
  void setMarker(ReaderMarker? marker) => this.marker = marker;
}

/// A reader that is ready and shows nothing: records what it is asked.
final class _FakeReader implements ReaderPlacer {
  final placed = <int>[];
  ReaderMarker? marker;

  @override
  bool get isReady => true;

  @override
  ViewportFacts viewportFacts(int chapter, int block, double fraction) =>
      const ViewportFacts(markerFraction: 0.3, blockInView: true);

  @override
  Future<ReaderPlacement> placeAt({
    required int chapter,
    required int block,
    required double fraction,
    required double anchor,
    required bool animated,
    Duration duration = Duration.zero,
  }) async {
    placed.add(block);
    return ReaderPlacement.finished;
  }

  @override
  void setMarker(ReaderMarker? marker) => this.marker = marker;
}
