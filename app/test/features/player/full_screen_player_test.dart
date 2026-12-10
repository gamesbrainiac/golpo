// The golden is regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/full_screen_player_test.dart
@Tags(['player-ui'])
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';
import '../library/rows_harness.dart' show tinyPng;

FakeAudioBackend get _backend => testPlayer.backend;

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('play, pause, skips and chapters drive the engine', (
    tester,
  ) async {
    await ensurePlayerOpen(tester);
    testPlayer.clock.advance(const Duration(seconds: 60));
    await settlePlayer(tester);

    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(_backend.status.playing, isFalse);
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.tap(find.byKey(playerSkipForwardKey));
    await settlePlayer(tester);
    expect(_backend.position, const Duration(seconds: 90));
    await tester.tap(find.byKey(playerSkipBackKey));
    await settlePlayer(tester);
    expect(_backend.position, const Duration(seconds: 75));

    await tester.tap(find.byKey(playerNextChapterKey));
    await settlePlayer(tester);
    expect(_backend.position, const Duration(minutes: 30));
    expect(
      find.descendant(
        of: find.byKey(playerChapterButtonKey),
        matching: find.text('The Desert Planet'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(_backend.status.isSounding, isTrue);
  });

  testWidgets('the close control returns to the library', (tester) async {
    await ensurePlayerOpen(tester);
    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
    expect(find.byKey(playerCoverKey), findsNothing);
    expect(find.byKey(miniPlayerKey), findsOneWidget);
  });

  testWidgets('a book with a cover image shows it', (tester) async {
    final book = await testLibrary.addBook('Dune', coverPath: 'covers/d.png');
    testLibrary.coverFiles['covers/d.png'] = tinyPng;
    await pumpGolpoApp(tester);
    await tester.tap(find.text(book.title));
    await settlePlayer(tester);
    await tester.tap(find.byKey(miniPlayerOpenKey));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(playerCoverKey),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
  });

  testWidgets('every control has a label and a 44 point target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await ensurePlayerOpen(tester);
    for (final label in ['Close player', 'Previous chapter', 'Next chapter']) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
    for (final label in [
      'Skip back 15 seconds',
      'Pause',
      'Skip forward 30 seconds',
      'Playback speed, 1.0×',
      'Sleep timer',
      'Bookmarks',
      'Audio output, Phone',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    for (final key in [
      playerCloseKey,
      playerPreviousChapterKey,
      playerNextChapterKey,
      playerChapterButtonKey,
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(44), reason: '$key');
      expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
    }
    handle.dispose();
  });

  testWidgets('full-screen player in the light theme', tags: ['golden'], (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await ensurePlayerOpen(tester);
    await expectLater(
      find.byType(FullScreenPlayer),
      matchesGoldenFile('goldens/full_screen_player_light.png'),
    );
  });

  testWidgets('landscape golden on a tablet', tags: ['golden'], (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    useDevice(tester, tablet, landscape: true);
    await ensurePlayerOpen(tester);
    expectCoverLeftControlsRight(tester);
    await expectLater(
      find.byType(FullScreenPlayer),
      matchesGoldenFile('goldens/full_screen_player_landscape_tablet.png'),
    );
  });

  testWidgets('portrait golden on a tablet', tags: ['golden'], (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    useDevice(tester, tablet);
    await ensurePlayerOpen(tester);
    expect(
      tester.getSize(find.byKey(playerCoverKey)).width,
      lessThanOrEqualTo(400),
    );
    expect(tester.getSize(find.byKey(playerPlayPauseKey)).width, 76);
    await expectLater(
      find.byType(FullScreenPlayer),
      matchesGoldenFile('goldens/full_screen_player_portrait_tablet.png'),
    );
  });

  testWidgets('rotating keeps playback, the route and a scrubber drag', (
    tester,
  ) async {
    useDevice(tester, phone);
    await ensurePlayerOpen(tester);
    final player = tester.element(find.byType(FullScreenPlayer));
    final calls = List.of(_backend.calls);

    // Hold a drag on the scrubber, then turn the phone over and back.
    final rect = tester.getRect(find.byKey(playerScrubberKey));
    final y = rect.center.dy;
    final gesture = await tester.startGesture(
      Offset(rect.left + 8 + (rect.width - 16) * 0.25, y),
      kind: PointerDeviceKind.touch,
    );
    await gesture.moveTo(Offset(rect.center.dx, y));
    await tester.pump();
    String elapsed() => tester.widget<Text>(find.byKey(playerElapsedKey)).data!;
    expect(elapsed(), '15:00');

    for (final landscape in [true, false, true]) {
      await rotateDevice(tester, landscape: landscape);
      expect(tester.element(find.byType(FullScreenPlayer)), same(player));
      expect(find.byKey(playerCoverKey), findsOneWidget);
      expect(elapsed(), '15:00', reason: 'drag kept, landscape $landscape');
      expect(_backend.calls, calls, reason: 'no engine command');
      expect(_backend.status.isSounding, isTrue);
      expect(_backend.position, Duration.zero);
    }
    expectCoverLeftControlsRight(tester);

    await gesture.up();
    await settlePlayer(tester);
    expect(_backend.position, const Duration(minutes: 15));
  });

  testWidgets('a short landscape phone scrolls instead of overflowing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    useDevice(tester, phone, landscape: true, cutout: true);
    tester.view.physicalSize = const Size(640, 360);
    await ensurePlayerOpen(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Every control can be scrolled into reach, and the close control is
    // in view without scrolling.
    expect(tester.getRect(find.byKey(playerCloseKey)).bottom, lessThan(360));
    await tester.scrollUntilVisible(
      find.byKey(playerOutputKey),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
    expect(find.byKey(playerCoverKey), findsNothing);
  });

  testWidgets('landscape controls keep 44 point targets and a narrow column', (
    tester,
  ) async {
    useDevice(tester, tablet, landscape: true, cutout: true);
    await ensurePlayerOpen(tester);
    for (final key in [
      playerCloseKey,
      playerPreviousChapterKey,
      playerNextChapterKey,
      playerChapterButtonKey,
      playerSpeedKey,
      playerSleepTimerKey,
      playerBookmarksKey,
      playerOutputKey,
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(44), reason: '$key');
      expect(size.height, greaterThanOrEqualTo(44), reason: '$key');
    }
    final left = tester.getRect(find.byKey(playerPreviousChapterKey)).left;
    final right = tester.getRect(find.byKey(playerNextChapterKey)).right;
    expect(right - left, lessThanOrEqualTo(520));
  });
}
