// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/player_layout_test.dart
@Tags(['player-ui'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _sizes = <(String, Size, bool)>[
  ('phone portrait', Size(390, 844), false),
  ('small phone 320 by 568', Size(320, 568), false),
  ('phone landscape', Size(844, 390), true),
  ('short landscape phone', Size(640, 360), true),
  ('tablet landscape', Size(1280, 800), true),
  ('tablet portrait', Size(800, 1280), false),
];

const _scales = [1.0, 1.3, 1.5, 2.0];

FakeAudioBackend get _backend => testPlayer.backend;

Future<void> _openPlayer(
  WidgetTester tester,
  Size size, {
  required bool landscape,
  required double scale,
}) async {
  useDevice(tester, phone, landscape: landscape, textScale: scale, size: size);
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  group('layout at every size and text scale', () {
    for (final (name, size, landscape) in _sizes) {
      for (final scale in _scales) {
        testWidgets('$name at ${(scale * 100).round()} percent text', (
          tester,
        ) async {
          await _openPlayer(tester, size, landscape: landscape, scale: scale);
          await expectPlayerUsable(tester, '$name $scale');
        });
      }
    }
  });

  group('long titles', () {
    for (final (name, size, landscape) in _sizes) {
      testWidgets('$name at 200 percent with a long title and author', (
        tester,
      ) async {
        playerScenario
          ..title =
              'The Extraordinarily Long Title of an Audiobook That Never '
              'Seems to End and Keeps Going Well Beyond Two Lines'
          ..author = 'A Very Distinguished Author With Many Names Indeed';
        await _openPlayer(tester, size, landscape: landscape, scale: 2);
        await expectPlayerUsable(tester, name);
      });
    }

    testWidgets('a long chapter title wraps inside its button', (tester) async {
      useDevice(tester, phone, textScale: 2, size: const Size(320, 568));
      await testLibrary.repository.createBook(
        const NewBook(
          title: 'Dune',
          author: 'Frank Herbert',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
          chapters: [
            NewBookChapter(
              title: 'A chapter whose name is far too long for one line',
              startMs: 0,
              endMs: 3600000,
            ),
          ],
        ),
      );
      await pumpGolpoApp(tester);
      await revealInLibrary(tester, find.text('Dune'));
      await tester.tap(find.text('Dune'));
      await settlePlayer(tester);
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();
      await expectPlayerUsable(tester, 'long chapter title');
      final button = tester.getRect(find.byKey(playerChapterButtonKey));
      expect(button.width, lessThanOrEqualTo(320));
    });
  });

  group('small screen', () {
    testWidgets('320 by 568 at 100 percent fits without scrolling', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        const Size(320, 568),
        landscape: false,
        scale: 1,
      );
      // Everything is on screen at once, the cover took what was left.
      for (final key in playerTappableKeys) {
        expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
      }
      final cover = tester.getSize(find.byKey(playerCoverKey));
      expect(cover.width, greaterThanOrEqualTo(80));
      expect(cover.width, lessThan(280));
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.maxScrollExtent, 0);
      expect(
        tester.getRect(find.byKey(playerOutputKey)).bottom,
        lessThanOrEqualTo(568),
      );
    });

    testWidgets('the cover is smaller than on a normal phone', (tester) async {
      await _openPlayer(
        tester,
        const Size(390, 844),
        landscape: false,
        scale: 1,
      );
      final normal = tester.getSize(find.byKey(playerCoverKey)).width;
      await _openPlayer(
        tester,
        const Size(320, 568),
        landscape: false,
        scale: 1,
      );
      expect(
        tester.getSize(find.byKey(playerCoverKey)).width,
        lessThan(normal),
      );
    });

    testWidgets(
      'the transport controls are on screen at 200 percent on a phone',
      (tester) async {
        await _openPlayer(
          tester,
          const Size(390, 844),
          landscape: false,
          scale: 2,
        );
        for (final key in [
          playerPlayPauseKey,
          playerSkipBackKey,
          playerSkipForwardKey,
        ]) {
          expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
        }
      },
    );

    testWidgets('the close control stays on screen while the body scrolls', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        const Size(320, 568),
        landscape: false,
        scale: 2,
      );
      await tester.scrollUntilVisible(
        find.byKey(playerOutputKey),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(playerCloseKey).hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(playerCloseKey));
      await tester.pumpAndSettle();
      expect(find.byKey(playerCoverKey), findsNothing);
    });

    testWidgets('the four controls go two by two when the labels do not fit', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        const Size(390, 844),
        landscape: false,
        scale: 2,
      );
      final speed = tester.getRect(find.byKey(playerSpeedKey));
      final bookmarks = tester.getRect(find.byKey(playerBookmarksKey));
      expect(bookmarks.top, greaterThan(speed.bottom - 1));
      await _openPlayer(
        tester,
        const Size(390, 844),
        landscape: false,
        scale: 1,
      );
      expect(
        tester.getRect(find.byKey(playerSpeedKey)).top,
        tester.getRect(find.byKey(playerBookmarksKey)).top,
      );
    });
  });

  group('error state', () {
    final errorPanel = find.byKey(playerErrorKey);
    final retry = find.byKey(playerRetryKey);
    final skipFile = find.byKey(playerSkipFileKey);

    String path(String bookId, String file) =>
        '$testStorageRoot/Books/$bookId/$file';

    Future<LibraryBook> seed(List<String> files) =>
        testLibrary.repository.createBook(
          NewBook(
            title: 'Two Parts',
            author: 'An Author',
            files: [
              for (final f in files)
                NewBookFile(relativePath: f, durationMs: 3600000),
            ],
          ),
        );

    Future<void> openPlayerWithBook(WidgetTester tester) async {
      await pumpGolpoApp(tester);
      await revealInLibrary(tester, find.text('Two Parts'));
      await tester.tap(find.text('Two Parts'));
      await settlePlayer(tester);
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();
    }

    testWidgets('a missing file offers Retry and Skip file; both drive the '
        'engine and the error clears on recovery', (tester) async {
      final book = await seed(['1.mp3', '2.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      await openPlayerWithBook(tester);

      expect(errorPanel, findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(playerErrorMessageKey)).data,
        'A file of this book is missing (1.mp3).',
      );
      expect(retry, findsOneWidget);
      expect(skipFile, findsOneWidget);
      expect(find.byKey(playerPlayPauseKey).hitTestable(), findsOneWidget);
      expect(find.byKey(playerTitleKey), findsOneWidget);

      // Retry while the file is still missing ends in the same error.
      await tester.tap(retry);
      await settlePlayer(tester);
      expect(errorPanel, findsOneWidget);

      // Retry once the file is back plays and clears the error.
      _backend.missingLocations.clear();
      await tester.tap(retry);
      await settlePlayer(tester);
      expect(errorPanel, findsNothing);
      expect(_backend.status.isSounding, isTrue);
    });

    testWidgets('Skip file continues with the next file', (tester) async {
      final book = await seed(['1.mp3', '2.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      await openPlayerWithBook(tester);
      await tester.tap(skipFile);
      await settlePlayer(tester);
      expect(errorPanel, findsNothing);
      expect(_backend.currentIndex, 1);
      expect(_backend.status.isSounding, isTrue);
    });

    testWidgets('the only file missing offers Retry but no Skip file', (
      tester,
    ) async {
      final book = await seed(['1.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      await openPlayerWithBook(tester);
      expect(errorPanel, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(skipFile, findsNothing);
    });

    for (final (kind, message, text) in [
      (
        BackendErrorKind.decode,
        'broken frame',
        'A file of this book cannot be played',
      ),
      (BackendErrorKind.interrupted, null, 'Playback was interrupted.'),
      (
        BackendErrorKind.unknown,
        'boom',
        'Playback stopped because of an error.',
      ),
    ]) {
      testWidgets('a ${kind.name} error shows its message and the actions '
          'the engine offers', (tester) async {
        await seed(['1.mp3', '2.mp3']);
        await openPlayerWithBook(tester);
        expect(errorPanel, findsNothing);
        _backend.injectError(
          BackendError(kind, fileIndex: 0, message: message),
        );
        await settlePlayer(tester);

        expect(errorPanel, findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(playerErrorMessageKey)).data,
          startsWith(text),
        );
        final error = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        ).read(playbackStateProvider).requireValue.error!;
        expect(error.kind.name, kind.name);
        expect(retry.evaluate().isNotEmpty, error.canRetry);
        expect(skipFile.evaluate().isNotEmpty, error.canSkip);
        // The transport controls stay.
        expect(find.byKey(playerPlayPauseKey).hitTestable(), findsOneWidget);
        expect(find.byKey(playerCloseKey).hitTestable(), findsOneWidget);

        if (error.canRetry) {
          await tester.tap(retry);
          await settlePlayer(tester);
          expect(errorPanel, findsNothing);
        }
      });
    }

    testWidgets('the message is a live region and the actions are buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final book = await seed(['1.mp3', '2.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      await openPlayerWithBook(tester);
      final message = tester.getSemantics(
        find.descendant(
          of: errorPanel,
          matching: find.bySemanticsLabel(
            'Two Parts. A file of this book is missing (1.mp3).',
          ),
        ),
      );
      expect(
        message.flagsCollection.isLiveRegion,
        isTrue,
        reason: 'announced when it appears',
      );
      for (final key in [playerRetryKey, playerSkipFileKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(size.width, greaterThanOrEqualTo(44));
      }
      expect(find.bySemanticsLabel('Retry'), findsWidgets);
      handle.dispose();
    });

    testWidgets('the error is shown and usable at every size at 200 percent', (
      tester,
    ) async {
      // One size per test run is enough to catch overflow; the loop reuses
      // the app by re-applying the device.
      final book = await seed(['1.mp3', '2.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      useDevice(tester, phone, textScale: 2, size: const Size(320, 568));
      await openPlayerWithBook(tester);
      expect(errorPanel, findsOneWidget);
      for (final (name, size, landscape) in _sizes) {
        device
          ..landscape = landscape
          ..sizeOverride = size;
        applyDevice(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        for (final key in [playerRetryKey, playerSkipFileKey]) {
          await tester.ensureVisible(find.byKey(key));
          await tester.pump();
          expect(
            find.byKey(key).hitTestable(),
            findsOneWidget,
            reason: '$name $key',
          );
        }
      }
    });

    testWidgets('error golden at 390 by 844', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      final book = await seed(['1.mp3', '2.mp3']);
      _backend.missingLocations.add(path(book.id, '1.mp3'));
      await openPlayerWithBook(tester);
      await expectLater(
        find.byType(FullScreenPlayer),
        matchesGoldenFile('goldens/full_screen_player_error.png'),
      );
    });
  });

  testWidgets('200 percent text golden on a phone', tags: ['golden'], (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await _openPlayer(tester, const Size(390, 844), landscape: false, scale: 2);
    await expectLater(
      find.byType(FullScreenPlayer),
      matchesGoldenFile('goldens/full_screen_player_text_200.png'),
    );
  });

  testWidgets('the mini player keeps its inline error line', (tester) async {
    final book = await testLibrary.repository.createBook(
      const NewBook(
        title: 'Solo',
        files: [NewBookFile(relativePath: '1.mp3', durationMs: 3600000)],
      ),
    );
    _backend.missingLocations.add('$testStorageRoot/Books/${book.id}/1.mp3');
    await pumpGolpoApp(tester);
    await revealInLibrary(tester, find.text('Solo'));
    await tester.tap(find.text('Solo'));
    await settlePlayer(tester);
    expect(find.byKey(miniPlayerRetryKey), findsOneWidget);
  });
}
