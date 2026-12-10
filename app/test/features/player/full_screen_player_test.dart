// The golden is regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/full_screen_player_test.dart
@Tags(['player-ui'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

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
    expect(find.byKey(const ValueKey('now-playing-bar')), findsOneWidget);
  });

  testWidgets('a book with a cover image shows it', (tester) async {
    final book = await testLibrary.addBook('Dune', coverPath: 'covers/d.png');
    testLibrary.coverFiles['covers/d.png'] = tinyPng;
    await pumpGolpoApp(tester);
    await tester.tap(find.text(book.title));
    await settlePlayer(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('now-playing-bar')),
        matching: find.text('Dune'),
      ),
    );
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
}
