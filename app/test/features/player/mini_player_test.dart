import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/text_panel_checks.dart';

final _bar = find.byKey(miniPlayerKey);
final _playPause = find.byKey(miniPlayerPlayPauseKey);
final _skipForward = find.byKey(miniPlayerSkipForwardKey);
final _retry = find.byKey(miniPlayerRetryKey);
final _skipFile = find.byKey(miniPlayerSkipFileKey);

FakeAudioBackend get _backend => testPlayer.backend;

/// The absolute path of a seeded book's file, as the book source resolves it.
String _path(String bookId, String file) =>
    '$testStorageRoot/Books/$bookId/$file';

/// Seeds a book with [files] (one hour each by default).
Future<LibraryBook> _seedBook(String title, List<String> files) =>
    testLibrary.repository.createBook(
      NewBook(
        title: title,
        files: [
          for (final f in files)
            NewBookFile(relativePath: f, durationMs: 3600000),
        ],
      ),
    );

/// Lets the engine's queued work and the drift queries behind it finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Moves the fake clock (the backend plays on it) and redraws.
Future<void> _play(WidgetTester tester, Duration by) async {
  testPlayer.clock.advance(by);
  await _settle(tester);
}

/// Taps the book's row (which also opens the full-screen player) and closes
/// the full-screen player again, so the mini player shows.
Future<void> _tapBook(WidgetTester tester, String title) =>
    _tapRow(tester, find.text(title));

Future<void> _tapRow(WidgetTester tester, Finder row) async {
  await tester.tap(row);
  await _settle(tester);
  await tester.pumpAndSettle();
  if (find.byKey(playerCloseKey).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
  }
}

PlaybackEngine _engine(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(playbackEngineProvider)
        .requireValue;

void main() {
  testWidgets('no bar and nothing loaded until a book is tapped', (
    tester,
  ) async {
    // Never played, so the restore at launch (task 2.8) has nothing to load:
    // the engine exists after the first frame but the backend is untouched.
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    expect(_bar, findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(
      container.read(playbackRestoreProvider).value,
      RestoreOutcome.noLastBook,
    );
    expect(_engine(tester).loadRequested, isFalse);
    expect(_backend.calls, isEmpty);
  });

  testWidgets('tapping a book loads and plays it and shows the mini player', (
    tester,
  ) async {
    final book = await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');

    final load = _backend.callsNamed('load').single;
    expect(load.args.first, [BackendSource(_path(book.id, 'a.mp3'))]);
    expect(_backend.callsNamed('play'), hasLength(1));
    expect(_backend.status.isSounding, isTrue);
    expect(
      find.descendant(of: _bar, matching: find.text('Dune')),
      findsAtLeast(1),
    );
    expect(byTooltipMessage('Skip forward 30 seconds'), findsOneWidget);
    expect(byTooltipMessage('Pause'), findsOneWidget);
  });

  testWidgets('the progress line follows the position', (tester) async {
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    double progress() => tester
        .widget<LinearProgressIndicator>(find.byKey(miniPlayerProgressKey))
        .value!;
    expect(progress(), 0);
    await _play(tester, const Duration(minutes: 30));
    expect(progress(), closeTo(0.5, 0.01));
  });

  testWidgets('play, pause and the skip buttons drive the engine', (
    tester,
  ) async {
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    await _play(tester, const Duration(seconds: 60));

    await tester.tap(_playPause);
    await _settle(tester);
    expect(_backend.callsNamed('pause'), isNotEmpty);
    expect(_backend.status.playing, isFalse);
    expect(byTooltipMessage('Play'), findsOneWidget);

    await tester.tap(_skipForward);
    await _settle(tester);
    expect(_backend.position, const Duration(seconds: 90));
    expect(byTooltipMessage('Skip forward 30 seconds'), findsOneWidget);

    await tester.tap(_playPause);
    await _settle(tester);
    expect(_backend.status.isSounding, isTrue);
    expect(byTooltipMessage('Pause'), findsOneWidget);
  });

  testWidgets('app lifecycle: paused and detached save the position', (
    tester,
  ) async {
    final book = await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    // Between two periodic saves (every 5 s of audio).
    await _play(tester, const Duration(seconds: 7));

    Future<int?> saved() async =>
        (await DriftProgressStore(testLibrary.db).getProgress(book.id))
            ?.positionMs;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    expect(await saved(), 7000);
    expect(_backend.status.isSounding, isTrue, reason: 'keeps playing');

    await _play(tester, const Duration(seconds: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await _settle(tester);
    expect(await saved(), 9000);
  });

  testWidgets('the engine is disposed with the scope and saves first', (
    tester,
  ) async {
    final book = await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    await _play(tester, const Duration(seconds: 3));
    final engine = _engine(tester);
    var closed = false;
    engine.states.listen(null, onDone: () => closed = true);

    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    expect(_backend.status.playing, isFalse, reason: 'paused on dispose');
    // The final save goes through the database outside the widget tree's
    // fake time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(closed, isTrue);
    final saved = await DriftProgressStore(testLibrary.db).getProgress(book.id);
    expect(saved?.positionMs, 3000);
  });

  testWidgets('a missing file shows the error line with Retry and Skip file', (
    tester,
  ) async {
    final book = await _seedBook('Two Parts', ['1.mp3', '2.mp3']);
    final first = _path(book.id, '1.mp3');
    _backend.missingLocations.add(first);
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Two Parts');

    expect(find.text('A file of this book is missing (1.mp3).'), findsOne);
    expect(_retry, findsOneWidget);
    expect(_skipFile, findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Skip file'), findsOneWidget);

    // Still missing: Retry ends in the same error.
    await tester.tap(_retry);
    await _settle(tester);
    expect(_retry, findsOneWidget);

    // Skip file continues with the second file and plays.
    await tester.tap(_skipFile);
    await _settle(tester);
    expect(_retry, findsNothing);
    expect(_backend.currentIndex, 1);
    expect(_backend.status.isSounding, isTrue);
  });

  testWidgets('Retry plays once the file is back', (tester) async {
    final book = await _seedBook('Solo', ['1.mp3']);
    _backend.missingLocations.add(_path(book.id, '1.mp3'));
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Solo');
    expect(_skipFile, findsNothing, reason: 'no later file to skip to');

    _backend.missingLocations.clear();
    await tester.tap(_retry);
    await _settle(tester);
    expect(_retry, findsNothing);
    expect(_backend.status.isSounding, isTrue);
  });

  testWidgets('screen reader labels and 44 point targets', (tester) async {
    final handle = tester.ensureSemantics();
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    expect(
      find.bySemanticsLabel(RegExp(r'^Open player: Dune')),
      findsOneWidget,
    );
    for (final button in [_playPause, _skipForward]) {
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
    handle.dispose();
  });

  for (final (name, model, landscape, cover, play) in [
    ('phone', phone, false, 54.0, 54.0),
    ('phone landscape', phone, true, 54.0, 54.0),
    ('tablet', tablet, false, 64.0, 60.0),
    ('tablet landscape', tablet, true, 64.0, 60.0),
  ]) {
    testWidgets('sizes on a $name', (tester) async {
      useDevice(tester, model, landscape: landscape);
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      final art = find.descendant(of: _bar, matching: find.byType(BookCover));
      expect(tester.getSize(art), Size.square(cover));
      expect(tester.getSize(_playPause), Size.square(play));
      expect(tester.getSize(_skipForward).shortestSide, greaterThan(48));
      expect(tester.getSize(find.byKey(miniPlayerProgressKey)).height, 4);
    });
  }

  group('layouts at 200% text', () {
    for (final (name, model, landscape) in [
      ('phone portrait', phone, false),
      ('phone landscape', phone, true),
      ('tablet portrait', tablet, false),
      ('tablet landscape', tablet, true),
    ]) {
      testWidgets(name, (tester) async {
        useDevice(tester, model, landscape: landscape, textScale: 2);
        final book = await _seedBook(
          'A very long audiobook title that never ends ' * 3,
          ['1.mp3', '2.mp3'],
        );
        _backend.missingLocations.add(_path(book.id, '1.mp3'));
        await pumpGolpoApp(tester);
        // Opened without the row tap, which would also open the full-screen
        // player over the bar this test measures.
        final opening = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        ).read(playBookProvider)(book.id);
        await _settle(tester);
        await opening;
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(_bar, findsOneWidget);
        final window = tester.view.physicalSize;
        for (final target in [_playPause, _skipForward, _retry, _skipFile]) {
          final rect = tester.getRect(target);
          expect(rect.height, greaterThanOrEqualTo(44), reason: '$target');
          expect(rect.bottom, lessThanOrEqualTo(window.height));
          expect(rect.right, lessThanOrEqualTo(window.width));
        }
        // Above the bottom bar in portrait, beside the rail in landscape.
        final bar = tester.getRect(_bar);
        if (landscape) {
          expect(bar.left, greaterThan(0), reason: 'the rail is on the left');
        } else {
          expect(bar.bottom, lessThan(window.height - 40));
        }
      });
    }
  });

  group('shell integration', () {
    final player = find.byKey(const ValueKey('player-close'));

    Future<void> openFromMini(WidgetTester tester) async {
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();
    }

    for (final (name, model, landscape) in [
      ('bar layout', phone, false),
      ('rail layout', tablet, true),
    ]) {
      testWidgets('visible on every tab in the $name', (tester) async {
        useDevice(tester, model, landscape: landscape);
        await testLibrary.addBook('Dune');
        await pumpGolpoApp(tester);
        await _tapBook(tester, 'Dune');
        for (final destination in primaryDestinations) {
          await tester.tap(navDestination(destination.label));
          await tester.pumpAndSettle();
          expect(_bar, findsOneWidget, reason: destination.label);
          final rect = tester.getRect(_bar);
          if (landscape) {
            final rail = tester.getRect(
              find.byKey(const ValueKey('shell-rail')),
            );
            expect(rect.left, greaterThanOrEqualTo(rail.right));
            expect(
              rect.bottom,
              closeTo(
                tester.view.physicalSize.height / tester.view.devicePixelRatio,
                1,
              ),
            );
          } else {
            final bar = tester.getRect(find.byKey(const ValueKey('shell-bar')));
            expect(rect.bottom, lessThanOrEqualTo(bar.top + 0.5));
          }
        }
      });
    }

    testWidgets('open and dismiss keep the tab and the playback', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      await tester.tap(navDestination('Settings'));
      await tester.pumpAndSettle();
      await _play(tester, const Duration(seconds: 10));

      await openFromMini(tester);
      expect(player, findsOneWidget);
      expect(_bar, findsNothing, reason: 'the player covers the shell');
      await tester.tap(player);
      await tester.pumpAndSettle();

      expect(player, findsNothing);
      expect(_bar, findsOneWidget);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(_backend.status.isSounding, isTrue);
      expect(_backend.position, const Duration(seconds: 10));
    });

    testWidgets('system back dismisses the player instead of leaving', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      await openFromMini(tester);
      expect(player, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(player, findsNothing);
      expect(_bar, findsOneWidget);
      expect(systemPops, isEmpty);
    });

    testWidgets('a swipe up on the mini player opens the player', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      await tester.fling(
        find.byKey(miniPlayerOpenKey),
        const Offset(0, -200),
        1000,
      );
      await tester.pumpAndSettle();
      expect(player, findsOneWidget);
    });

    testWidgets('the player slides up, and not with reduced motion', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      final height =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;

      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(player, findsOneWidget);
      expect(tester.getTopLeft(player).dy, greaterThan(height / 4));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(player).dy, lessThan(height / 4));
      await tester.tap(player);
      await tester.pumpAndSettle();

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pump();
      expect(tester.getTopLeft(player).dy, lessThan(height / 4));
      await tester.tap(player);
      await tester.pump();
      expect(player, findsNothing);
    });

    testWidgets('the mini player follows the dark theme', (tester) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tapBook(tester, 'Dune');
      final palette = Theme.of(tester.element(_bar)).extension<GolpoPalette>()!;
      expect(
        panelTint(tester),
        palette.raised.withValues(alpha: frostedPanelTint),
      );
    });
  });
}
