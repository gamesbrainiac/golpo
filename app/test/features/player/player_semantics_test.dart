// Semantics of the player: what a screen reader, a switch or a keyboard meets.
@Tags(['player-ui'])
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../theme/font_loader.dart';

FakeAudioBackend get _backend => testPlayer.backend;

PlaybackEngine _engine(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(playbackEngineProvider)
        .requireValue;

SemanticsData _data(WidgetTester tester, Key key) =>
    nodeOf(tester, key).getSemanticsData();

/// The announcements sent to the platform while the test runs.
List<String> _captureAnnouncements(WidgetTester tester) {
  final heard = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = message as Map;
      if (map['type'] == 'announce') {
        heard.add((map['data'] as Map)['message'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return heard;
}

/// The labels of the nodes a screen reader visits, in order.
List<String> _traversal(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

const _readingOrder = [
  'Close player',
  'Queue',
  'Dune',
  'Frank Herbert',
  'Chapter 1 of 2, Opening',
  'Position',
  '1 hour left in book',
  'Previous chapter',
  'Skip back 15 seconds',
  'Pause',
  'Skip forward 30 seconds',
  'Next chapter',
  'Speed, 1.0 times',
  'Sleep timer',
  'Bookmarks',
  'Output: Phone',
];

void main() {
  setUpAll(loadGolpoFonts);

  group('controls', () {
    testWidgets('each has one node with a role, a label and a tap action', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await ensurePlayerOpen(tester);
      final controls = <(Key, String)>[
        (playerCloseKey, 'Close player'),
        (playerQueueKey, 'Queue'),
        (playerChapterButtonKey, 'Chapter 1 of 2, Opening'),
        (playerPreviousChapterKey, 'Previous chapter'),
        (playerSkipBackKey, 'Skip back 15 seconds'),
        (playerPlayPauseKey, 'Pause'),
        (playerSkipForwardKey, 'Skip forward 30 seconds'),
        (playerNextChapterKey, 'Next chapter'),
        (playerSpeedKey, 'Speed, 1.0 times'),
        (playerSleepTimerKey, 'Sleep timer'),
        (playerBookmarksKey, 'Bookmarks'),
        (playerOutputKey, 'Output: Phone'),
      ];
      for (final (key, label) in controls) {
        final data = _data(tester, key);
        expect(data.label, label, reason: '$key');
        expect(data.flagsCollection.isButton, isTrue, reason: label);
        expect(data.hasAction(SemanticsAction.tap), isTrue, reason: label);
        expect(data.tooltip, isEmpty, reason: '$label has no second label');
        expect(
          find.semantics.byLabel(label).evaluate(),
          hasLength(1),
          reason: '$label is read once',
        );
      }
      expect(_data(tester, playerChapterButtonKey).hint, isNotEmpty);
      expect(_data(tester, playerTitleKey).flagsCollection.isHeader, isTrue);
      releaseScreenReader();
    });

    testWidgets('decorative parts are not read', (tester) async {
      ensureScreenReader(tester);
      await ensurePlayerOpen(tester);
      expect(find.bySemanticsLabel(RegExp('Cover')), findsNothing);
      // The scrubber says the position; its two clocks are not read again.
      expect(find.semantics.byLabel(RegExp(r'^-?\d+:\d\d$')), findsNothing);
      expect(
        find.semantics.byLabel('1 hour left in book').evaluate(),
        hasLength(1),
      );
      releaseScreenReader();
    });

    testWidgets('the play control follows the state and the other controls', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await ensurePlayerOpen(tester);
      expect(_data(tester, playerPlayPauseKey).label, 'Pause');
      performSemantics(tester, playerPlayPauseKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(_data(tester, playerPlayPauseKey).label, 'Play');
      expect(_backend.status.isSounding, isFalse);
      performSemantics(tester, playerPlayPauseKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(_data(tester, playerPlayPauseKey).label, 'Pause');
      performSemantics(tester, playerSkipForwardKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 30));
      performSemantics(tester, playerSkipBackKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 15));
      releaseScreenReader();
    });

    testWidgets('the interval is in the skip labels', (tester) async {
      ensureScreenReader(tester);
      playerScenario
        ..skipBack = const Duration(seconds: 10)
        ..skipForward = const Duration(seconds: 45);
      await ensurePlayerOpen(tester);
      expect(_data(tester, playerSkipBackKey).label, 'Skip back 10 seconds');
      expect(
        _data(tester, playerSkipForwardKey).label,
        'Skip forward 45 seconds',
      );
      releaseScreenReader();
    });

    testWidgets('the chapter controls are disabled at the ends', (
      tester,
    ) async {
      ensureScreenReader(tester);
      playerScenario.withChapters = false;
      await ensurePlayerOpen(tester);
      for (final key in [playerPreviousChapterKey, playerNextChapterKey]) {
        final data = _data(tester, key);
        expect(data.flagsCollection.isEnabled, ui.Tristate.isFalse);
        expect(data.hasAction(SemanticsAction.tap), isFalse);
      }
      releaseScreenReader();
    });

    testWidgets('an error is a live region with its actions beside it', (
      tester,
    ) async {
      ensureScreenReader(tester);
      playerScenario.fileError = true;
      await ensurePlayerOpen(tester);
      await tester.pumpAndSettle();
      final panel = find.semantics.byPredicate(
        (node) => node.getSemanticsData().flagsCollection.isLiveRegion,
      );
      expect(panel.evaluate(), hasLength(1));
      expect(panel.evaluate().single.label, startsWith('Dune.'));
      for (final key in [playerRetryKey, playerSkipFileKey]) {
        final data = _data(tester, key);
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
      }
      // Nothing to adjust while the book is failing.
      final slider = _data(tester, playerScrubberKey);
      expect(slider.flagsCollection.isSlider, isTrue);
      expect(slider.hasAction(SemanticsAction.increase), isFalse);
      expect(slider.hasAction(SemanticsAction.decrease), isFalse);
      releaseScreenReader();
    });

    testWidgets('while the book loads the scrubber offers nothing to adjust', (
      tester,
    ) async {
      ensureScreenReader(tester);
      final gate = Completer<void>();
      _backend.gate = (call) => gate.future;
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      await ensurePlayerOpen(tester);
      final slider = _data(tester, playerScrubberKey);
      expect(slider.label, 'Position');
      expect(slider.hasAction(SemanticsAction.increase), isFalse);
      expect(
        _data(tester, playerCloseKey).hasAction(SemanticsAction.tap),
        isTrue,
      );
      gate.complete();
      await settlePlayer(tester);
      releaseScreenReader();
    });
  });

  group('the scrubber is adjustable', () {
    Future<void> open(WidgetTester tester, {Duration? forward}) async {
      ensureScreenReader(tester);
      playerScenario.skipForward = forward ?? const Duration(seconds: 30);
      playerScenario.skipBack = const Duration(seconds: 15);
      await ensurePlayerOpen(tester);
    }

    int seeks() => _backend.callsNamed('seek').length;

    testWidgets('it is a slider that reads the position in words', (
      tester,
    ) async {
      await open(tester);
      await _engine(tester).seek(const Duration(minutes: 12, seconds: 3));
      // Paused, the spoken value is exact.
      await _engine(tester).pause();
      await settlePlayer(tester);
      final data = _data(tester, playerScrubberKey);
      expect(data.flagsCollection.isSlider, isTrue);
      expect(data.flagsCollection.isFocused, isNot(ui.Tristate.none));
      expect(data.label, 'Position');
      expect(data.value, '12 minutes 3 seconds of 30 minutes');
      expect(data.increasedValue, '12 minutes 33 seconds of 30 minutes');
      expect(data.decreasedValue, '11 minutes 48 seconds of 30 minutes');
      expect(data.hasAction(SemanticsAction.increase), isTrue);
      expect(data.hasAction(SemanticsAction.decrease), isTrue);
      releaseScreenReader();
    });

    testWidgets('increase and decrease seek once each by the skip interval', (
      tester,
    ) async {
      await open(tester);
      await _engine(tester).seek(const Duration(minutes: 10));
      await settlePlayer(tester);
      final before = seeks();
      performSemantics(tester, playerScrubberKey, SemanticsAction.increase);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(minutes: 10, seconds: 30));
      expect(seeks(), before + 1);
      performSemantics(tester, playerScrubberKey, SemanticsAction.decrease);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(minutes: 10, seconds: 15));
      expect(seeks(), before + 2);
      expect(find.byKey(playerElapsedKey), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(playerElapsedKey)).data, '10:15');
      releaseScreenReader();
    });

    testWidgets('it clamps at both ends of the chapter without seeking', (
      tester,
    ) async {
      await open(tester, forward: const Duration(seconds: 90));
      await _engine(tester).seek(const Duration(seconds: 10));
      await settlePlayer(tester);
      performSemantics(tester, playerScrubberKey, SemanticsAction.decrease);
      await settlePlayer(tester);
      expect(_backend.position, Duration.zero, reason: 'back 15 stops at 0');
      final atStart = seeks();
      performSemantics(tester, playerScrubberKey, SemanticsAction.decrease);
      await settlePlayer(tester);
      expect(seeks(), atStart, reason: 'already at the start');

      await _engine(tester).seek(const Duration(minutes: 59, seconds: 30));
      await settlePlayer(tester);
      performSemantics(tester, playerScrubberKey, SemanticsAction.increase);
      await settlePlayer(tester);
      expect(
        _backend.position,
        const Duration(minutes: 60),
        reason: 'forward 90 stops at the end of the last chapter',
      );
      final atEnd = seeks();
      performSemantics(tester, playerScrubberKey, SemanticsAction.increase);
      await settlePlayer(tester);
      expect(seeks(), atEnd, reason: 'already at the end');
      releaseScreenReader();
    });

    testWidgets('arrow keys step like the actions, with a visible focus', (
      tester,
    ) async {
      await open(tester);
      final ring = paints
        ..circle(style: PaintingStyle.fill)
        ..circle(style: PaintingStyle.stroke);
      final bar = find
          .descendant(
            of: find.byKey(playerScrubberKey),
            matching: find.byType(CustomPaint),
          )
          .first;
      expect(tester.renderObject(bar), isNot(ring), reason: 'no focus yet');

      performSemantics(tester, playerScrubberKey, SemanticsAction.focus);
      await tester.pump();
      // A key press is what puts the app in keyboard mode, where the ring
      // shows.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 30));
      expect(tester.renderObject(bar), ring, reason: 'focus ring shows');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 60));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 45));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await settlePlayer(tester);
      expect(_backend.position, const Duration(seconds: 45));
      releaseScreenReader();
    });

    testWidgets('keyboard focus walks past the scrubber with Tab', (
      tester,
    ) async {
      await open(tester);
      performSemantics(tester, playerScrubberKey, SemanticsAction.focus);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final data = _data(tester, playerScrubberKey);
      expect(data.flagsCollection.isFocused, ui.Tristate.isFalse);
      releaseScreenReader();
    });

    testWidgets('playing does not storm the screen reader with new values', (
      tester,
    ) async {
      await open(tester);
      final values = <String>{_data(tester, playerScrubberKey).value};
      final bookLeft = <String>{
        for (final n
            in find.semantics.byLabel(RegExp('left in book')).evaluate())
          n.label,
      };
      var updates = 0;
      var last = values.single;
      for (var second = 0; second < 60; second++) {
        testPlayer.clock.advance(const Duration(seconds: 1));
        await settlePlayer(tester);
        final data = _data(tester, playerScrubberKey);
        expect(data.flagsCollection.isLiveRegion, isFalse);
        if (data.value != last) {
          updates++;
          last = data.value;
        }
        values.add(data.value);
        for (final n
            in find.semantics.byLabel(RegExp('left in book')).evaluate()) {
          bookLeft.add(n.label);
        }
      }
      // One minute of audio: a new spoken value every ten seconds at most.
      expect(updates, lessThanOrEqualTo(6));
      expect(values.length, lessThanOrEqualTo(7));
      expect(bookLeft.length, lessThanOrEqualTo(2));
      // The picture still moves every second.
      expect(tester.widget<Text>(find.byKey(playerElapsedKey)).data, '1:00');
      releaseScreenReader();
    });
  });

  group('traversal and announcements', () {
    for (final landscape in [false, true]) {
      testWidgets('reading order, ${landscape ? 'landscape' : 'portrait'}', (
        tester,
      ) async {
        ensureScreenReader(tester);
        useDevice(tester, phone, landscape: landscape);
        await ensurePlayerOpen(tester);
        await tester.pumpAndSettle();
        expect(_traversal(tester), _readingOrder);
        releaseScreenReader();
      });
    }

    testWidgets('the error panel is read before the transport controls', (
      tester,
    ) async {
      ensureScreenReader(tester);
      playerScenario.fileError = true;
      await ensurePlayerOpen(tester);
      await tester.pumpAndSettle();
      final order = _traversal(tester);
      final panel = order.indexWhere((l) => l.startsWith('Dune.'));
      expect(panel, greaterThan(order.indexOf('Position')));
      expect(panel, lessThan(order.indexOf('Previous chapter')));
      expect(order.indexOf('Retry'), greaterThan(panel));
      expect(
        order.indexOf('Retry'),
        lessThan(order.indexOf('Previous chapter')),
      );
      releaseScreenReader();
    });

    testWidgets('next chapter announces the chapter it lands in', (
      tester,
    ) async {
      ensureScreenReader(tester);
      final heard = _captureAnnouncements(tester);
      await ensurePlayerOpen(tester);
      performSemantics(tester, playerNextChapterKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(heard, ['Chapter 2 of 2, The Desert Planet']);
      expect(
        _data(tester, playerChapterButtonKey).label,
        'Chapter 2 of 2, The Desert Planet',
      );
      performSemantics(tester, playerPreviousChapterKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(heard.last, 'Chapter 1 of 2, Opening');
      releaseScreenReader();
    });

    testWidgets('picking a chapter in the list announces it', (tester) async {
      ensureScreenReader(tester);
      final heard = _captureAnnouncements(tester);
      await ensurePlayerOpen(tester);
      await tester.tap(find.byKey(playerChapterButtonKey));
      await tester.pumpAndSettle();
      final row = _data(tester, chapterRowKey(1));
      expect(row.flagsCollection.isButton, isTrue);
      expect(row.hasAction(SemanticsAction.tap), isTrue);
      expect(
        _data(tester, chapterRowKey(0)).flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );
      performSemantics(tester, chapterRowKey(1), SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(heard, ['Chapter 2 of 2, The Desert Planet']);
      releaseScreenReader();
    });

    testWidgets('the speed sheet announces the choice it closes on', (
      tester,
    ) async {
      ensureScreenReader(tester);
      final heard = _captureAnnouncements(tester);
      await ensurePlayerOpen(tester);
      await tester.tap(find.byKey(playerSpeedKey));
      await tester.pumpAndSettle();
      expect(
        find.semantics.byLabel('Playback speed').evaluate(),
        isNotEmpty,
        reason: 'the sheet title and slider are labelled',
      );
      final preset = _data(tester, speedPresetKey(PlaybackSpeed.of(1.25)));
      expect(preset.label, '1.25 times');
      expect(preset.flagsCollection.isButton, isTrue);
      expect(preset.hasAction(SemanticsAction.tap), isTrue);
      performSemantics(
        tester,
        speedPresetKey(PlaybackSpeed.of(1.25)),
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(heard, isEmpty, reason: 'the focused preset says it already');
      expect(
        _data(
          tester,
          speedPresetKey(PlaybackSpeed.of(1.25)),
        ).flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );
      await tester.tap(find.byKey(speedUseForBookKey));
      await tester.pumpAndSettle();
      expect(heard, ['Speed 1.25 times, for this book']);
      expect(_data(tester, playerSpeedKey).label, 'Speed, 1.25 times');
      releaseScreenReader();
    });

    testWidgets('play and pause are not announced on top of the label', (
      tester,
    ) async {
      ensureScreenReader(tester);
      final heard = _captureAnnouncements(tester);
      await ensurePlayerOpen(tester);
      performSemantics(tester, playerPlayPauseKey, SemanticsAction.tap);
      await settlePlayer(tester);
      performSemantics(tester, playerSkipForwardKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(heard, isEmpty);
      releaseScreenReader();
    });
  });

  group('mini player', () {
    testWidgets('has labelled buttons with tap actions and a quiet progress', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await ensureBookLoaded(tester);
      final open = _data(tester, miniPlayerOpenKey);
      expect(open.label, 'Open player: Dune, Opening');
      expect(open.flagsCollection.isButton, isTrue);
      expect(open.hasAction(SemanticsAction.tap), isTrue);
      for (final (key, label) in [
        (miniPlayerPlayPauseKey, 'Pause'),
        (miniPlayerSkipForwardKey, 'Skip forward 30 seconds'),
      ]) {
        final data = _data(tester, key);
        expect(data.label, label);
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        expect(data.tooltip, isEmpty);
        expect(find.semantics.byLabel(label).evaluate(), hasLength(1));
      }
      expect(find.byKey(miniPlayerProgressKey), findsOneWidget);
      expect(
        find.semantics
            .byPredicate((n) => n.getSemanticsData().value.contains('%'))
            .evaluate(),
        isEmpty,
        reason: 'the progress line is decorative',
      );
      performSemantics(tester, miniPlayerPlayPauseKey, SemanticsAction.tap);
      await settlePlayer(tester);
      expect(_data(tester, miniPlayerPlayPauseKey).label, 'Play');
      releaseScreenReader();
    });

    testWidgets('an error is a live region', (tester) async {
      ensureScreenReader(tester);
      playerScenario.fileError = true;
      await ensureBookLoaded(tester);
      await tester.pumpAndSettle();
      final live = find.semantics.byPredicate(
        (node) => node.getSemanticsData().flagsCollection.isLiveRegion,
      );
      expect(live.evaluate(), hasLength(1));
      expect(live.evaluate().single.label, isNotEmpty);
      final retry = _data(tester, miniPlayerRetryKey);
      expect(retry.flagsCollection.isButton, isTrue);
      releaseScreenReader();
    });
  });

  group('accessibility guidelines', () {
    for (final (name, landscape, scale) in [
      ('portrait', false, 1.0),
      ('landscape', true, 1.0),
      ('portrait at 200 percent text', false, 2.0),
    ]) {
      testWidgets('tap targets and labels, $name', (tester) async {
        ensureScreenReader(tester);
        useDevice(tester, phone, landscape: landscape, textScale: scale);
        await ensurePlayerOpen(tester);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        releaseScreenReader();
      });
    }

    for (final brightness in Brightness.values) {
      testWidgets('text contrast, ${brightness.name} theme', (tester) async {
        ensureScreenReader(tester);
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await ensurePlayerOpen(tester);
        await tester.pumpAndSettle();
        if (!Platform.isMacOS) {
          // The guideline measures the most frequent DARK PIXEL in each text
          // box, so at 11 px it reads an anti-aliased edge pixel (a 37% blend
          // of ink and paper on Linux) instead of the declared ink. Pixel
          // checks are macOS-only (openspec/config.yaml); the declared pairs
          // are checked on every host by the test below.
          // ignore: avoid_print
          print(
            'contrast: pixel-sampled guideline skipped on '
            '${Platform.operatingSystem} (checked on macOS; declared colours '
            'checked everywhere)',
          );
          releaseScreenReader();
          return;
        }
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        releaseScreenReader();
      });
    }

    // Deterministic twin of the pixel test: the declared colours of the
    // player's small text (control-row labels, secondary and muted text) on
    // the surfaces they sit on, in both themes, at WCAG AA (4.5:1).
    for (final (name, palette) in [
      ('light', GolpoPalette.light),
      ('dark', GolpoPalette.dark),
    ]) {
      test('declared text colours reach 4.5:1, $name theme', () {
        double ratio(Color a, Color b) {
          final hi = a.computeLuminance() > b.computeLuminance() ? a : b;
          final lo = identical(hi, a) ? b : a;
          return (hi.computeLuminance() + 0.05) /
              (lo.computeLuminance() + 0.05);
        }

        for (final (label, fg) in [
          ('text', palette.text),
          ('textSecondary (control-row labels)', palette.textSecondary),
          ('muted (default small label)', palette.muted),
        ]) {
          for (final (surfaceName, bg) in [
            ('ground', palette.ground),
            ('surface', palette.surface),
            ('raised', palette.raised),
          ]) {
            expect(
              ratio(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$label on $surfaceName in the $name theme',
            );
          }
        }
      });
    }
  });
}
