import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/now_playing_bar.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/shell_harness.dart';

final _bar = find.byKey(nowPlayingBarKey);
final _playPause = find.byKey(const ValueKey('now-playing-play-pause'));
final _skipBack = find.byKey(const ValueKey('now-playing-skip-back'));
final _skipForward = find.byKey(const ValueKey('now-playing-skip-forward'));
final _retry = find.byKey(const ValueKey('now-playing-retry'));
final _skipFile = find.byKey(const ValueKey('now-playing-skipFile'));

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

Future<void> _tapBook(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await _settle(tester);
}

PlaybackEngine _engine(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(playbackEngineProvider)
        .requireValue;

void main() {
  testWidgets('no bar and no engine until a book is tapped', (tester) async {
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    expect(_bar, findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(container.read(playbackEngineProvider.exists), isFalse);
    expect(_backend.calls, isEmpty);
  });

  testWidgets('tapping a book loads and plays it and shows the bar', (
    tester,
  ) async {
    final book = await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');

    final load = _backend.callsNamed('load').single;
    expect(load.args.first, [BackendSource(_path(book.id, 'a.mp3'))]);
    expect(_backend.callsNamed('play'), hasLength(1));
    expect(_backend.status.isSounding, isTrue);
    expect(find.descendant(of: _bar, matching: find.text('Dune')), findsOne);
    expect(find.text('0:00 / 1:00:00'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('the bar follows the position as the clock advances', (
    tester,
  ) async {
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(tester);
    await _tapBook(tester, 'Dune');
    await _play(tester, const Duration(seconds: 65));
    expect(find.text('1:05 / 1:00:00'), findsOneWidget);
    await _play(tester, const Duration(minutes: 1));
    expect(find.text('2:05 / 1:00:00'), findsOneWidget);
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
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.tap(_skipForward);
    await _settle(tester);
    expect(find.text('1:30 / 1:00:00'), findsOneWidget);
    expect(_backend.position, const Duration(seconds: 90));

    await tester.tap(_skipBack);
    await _settle(tester);
    expect(_backend.position, const Duration(seconds: 75));
    expect(find.byTooltip('Skip back 15 seconds'), findsOneWidget);
    expect(find.byTooltip('Skip forward 30 seconds'), findsOneWidget);

    await tester.tap(_playPause);
    await _settle(tester);
    expect(_backend.status.isSounding, isTrue);
    expect(find.byTooltip('Pause'), findsOneWidget);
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
    expect(find.text('1:00:00 / 2:00:00'), findsOneWidget);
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
      find.bySemanticsLabel(RegExp(r'^Now playing: Dune, 0:00 / 1:00:00')),
      findsOneWidget,
    );
    for (final button in [_skipBack, _playPause, _skipForward]) {
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
    handle.dispose();
  });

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
        await tester.tap(find.textContaining('A very long').first);
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(_bar, findsOneWidget);
        final window = tester.view.physicalSize;
        for (final target in [
          _skipBack,
          _playPause,
          _skipForward,
          _retry,
          _skipFile,
        ]) {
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
}
