// Play while downloading (task 3.21 of add-search-and-downloads; design D14;
// downloads spec "Play while downloading"): the Play action on the Downloads
// row, the player on the app's real engine over a scripted book source and a
// fake backend (the engine, the source and the hand-over have their own core
// tests; the real pipeline is in wiring_test.dart). One fake clock moves the
// backend and the engine, so a stall takes no waiting.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/player/download_handover_providers.dart';
import 'package:golpo/features/player/download_wait_notice.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

const _hour = Duration(hours: 1);

/// The staged location of file [i].
String _staged(int i) => '/downloads/e0/staged/$i.mp3';

PlayableBook _book(String id, {int files = 3, String dir = 'staged'}) =>
    PlayableBook(
      id: id,
      title: 'Dracula',
      files: [
        for (var i = 0; i < files; i++)
          PlayableFile(
            index: i,
            location: '/downloads/e0/$dir/$i.mp3',
            duration: _hour,
          ),
      ],
    );

/// Lets the engine's queued work finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Future<void> _elapse(WidgetTester tester, Duration by) async {
  testPlayer.clock.advance(by);
  await _settle(tester);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

PlaybackEngine _engine(WidgetTester tester) =>
    _container(tester).read(playbackEngineProvider).requireValue;

void main() {
  const paused = DownloadEntryState.paused;
  const waiting = DownloadEntryState.waiting;
  const queued = DownloadEntryState.queued;
  const attention = DownloadEntryState.needsAttention;
  const finished = DownloadEntryState.finished;

  Finder playOf(DownloadItem item) =>
      find.byKey(downloadControlKey(item.id, 'play'));

  group('the Play action of a row', () {
    testWidgets('is there, first, for a book that can play: states that move '
        'or wait', (tester) async {
      useDevice(tester, phone, size: const Size(400, 1800));
      final s = downloadsScenario;
      final items = [
        s.item('Active', firstFileComplete: true, percent: 10),
        s.item('Paused', state: paused, firstFileComplete: true),
        s.item(
          'Waiting',
          state: waiting,
          reason: 'waiting-wifi',
          firstFileComplete: true,
        ),
        s.item('Queued', state: queued, firstFileComplete: true),
      ];
      s.controller.set(items);
      await openDownloadsTab(tester);
      for (final item in items) {
        expect(playOf(item), findsOneWidget, reason: item.entry.title);
      }
      // First in its row: left of Pause.
      final active = items.first;
      expect(
        tester.getTopLeft(playOf(active)).dx,
        lessThan(
          tester
              .getTopLeft(find.byKey(downloadControlKey(active.id, 'pause')))
              .dx,
        ),
      );
    });

    testWidgets('is absent before the first file, for text, for attention '
        'and for a finished book', (tester) async {
      useDevice(tester, phone, size: const Size(400, 1800));
      final s = downloadsScenario;
      final items = [
        s.item('No file yet', percent: 2),
        s.item(
          'A text',
          kind: DownloadKind.text,
          firstFileComplete: true,
          percent: 30,
        ),
        s.item(
          'Attention',
          state: attention,
          errorCode: 'verify-failed',
          fix: 'retry',
          firstFileComplete: true,
        ),
        s.item('Done', state: finished, percent: 100, firstFileComplete: true),
      ];
      s.controller.set(items);
      await openDownloadsTab(tester);
      for (final item in items) {
        expect(find.byKey(downloadRowKey(item.id)), findsOneWidget);
        expect(playOf(item), findsNothing, reason: item.entry.title);
      }
    });

    testWidgets('is named with the title, and a 44 point target at 200% '
        'text on a 320 pt phone', (tester) async {
      useDevice(tester, phone, textScale: 2, size: const Size(320, 1800));
      final s = downloadsScenario;
      final item = s.item(
        'Frankenstein; or, The Modern Prometheus',
        percent: 40,
        firstFileComplete: true,
      );
      s.controller.set([item]);
      final handle = tester.ensureSemantics();
      try {
        await openDownloadsTab(tester);
        expect(tester.takeException(), isNull);
        expect(
          find.bySemanticsLabel('Play Frankenstein; or, The Modern Prometheus'),
          findsOneWidget,
        );
        final size = tester.getSize(
          find.descendant(of: playOf(item), matching: find.byType(TextButton)),
        );
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('starts the book and shows the mini player; the Downloads '
        'tab stays', (tester) async {
      final s = downloadsScenario;
      final item = s.item('Dracula', percent: 10, firstFileComplete: true);
      s.bookSource = FakeBookSource()
        ..add(_book(item.entry.bookId), available: {0});
      s.controller.set([item]);
      await openDownloadsTab(tester);
      expect(find.byKey(miniPlayerKey), findsNothing);

      await tester.tap(playOf(item));
      await _settle(tester);
      await tester.pump();

      final backend = testPlayer.backend;
      expect(backend.callsNamed('load').single.args.first, [
        BackendSource(_staged(0)),
      ], reason: 'only the complete file is handed to the player');
      expect(backend.status.isSounding, isTrue);
      expect(find.byKey(miniPlayerKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(miniPlayerKey),
          matching: find.text('Dracula'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(downloadRowKey(item.id)), findsOneWidget);
      expect(
        find.byKey(playerCloseKey),
        findsNothing,
        reason: 'not full screen',
      );
    });

    testWidgets('says so when the player cannot take the book', (tester) async {
      final s = downloadsScenario;
      final item = s.item('Dracula', percent: 10, firstFileComplete: true);
      s.bookSource = FakeBookSource(); // the book is not known to it
      s.controller.set([item]);
      await openDownloadsTab(tester);
      await tester.tap(playOf(item));
      await _settle(tester);
      await tester.pump();
      expect(find.textContaining('cannot be played yet'), findsOneWidget);
      expect(testPlayer.backend.callsNamed('load'), isEmpty);
    });
  });

  group('the player while the book downloads', () {
    late FakeBookSource source;
    late DownloadItem item;
    late String bookId;

    Future<void> startPlaying(
      WidgetTester tester, {
      Set<int> available = const {0},
    }) async {
      final s = downloadsScenario;
      item = s.item('Dracula', percent: 10, firstFileComplete: true);
      bookId = item.entry.bookId;
      source = FakeBookSource()..add(_book(bookId), available: available);
      s.bookSource = source;
      s.controller.set([item]);
      await openDownloadsTab(tester);
      await tester.tap(playOf(item));
      await _settle(tester);
      await tester.pump();
    }

    final mini = find.byKey(miniPlayerKey);
    Finder inMini(Finder f) => find.descendant(of: mini, matching: f);

    testWidgets('more files arrive: they are appended without a reload or a '
        'pause', (tester) async {
      await startPlaying(tester);
      final backend = testPlayer.backend;
      await _elapse(tester, const Duration(minutes: 5));
      final before = _engine(tester).state.position;

      source.setAvailable(bookId, {0, 1, 2});
      await _settle(tester);

      expect(backend.callsNamed('load'), hasLength(1));
      final update = backend.callsNamed('updateSources').single;
      expect((update.args.first as List).length, 3);
      expect(backend.status.isSounding, isTrue);
      expect(_engine(tester).state.position, greaterThanOrEqualTo(before));
      expect(_engine(tester).state.status, PlaybackStatus.playing);
    });

    testWidgets('at the edge it waits, says so, and resumes by itself when '
        'the next file completes', (tester) async {
      await startPlaying(tester);
      await _elapse(tester, _hour);
      await _settle(tester);

      expect(_engine(tester).state.status, PlaybackStatus.waiting);
      expect(inMini(find.text('Waiting for download…')), findsOneWidget);
      expect(
        find.descendant(of: mini, matching: find.byKey(miniPlayerPlayPauseKey)),
        findsOneWidget,
      );
      expect(byTooltipMessage('Pause'), findsOneWidget, reason: 'still wanted');

      source.setAvailable(bookId, {0, 1});
      await _settle(tester);
      await _elapse(tester, const Duration(minutes: 1));

      final state = _engine(tester).state;
      expect(state.status, PlaybackStatus.playing);
      expect(state.fileIndex, 1);
      expect(inMini(find.text('Waiting for download…')), findsNothing);
    });

    testWidgets('after 30 seconds without progress it says the download '
        'stalled and offers Keep waiting and Stop; each is 44 points', (
      tester,
    ) async {
      await startPlaying(tester);
      await _elapse(tester, _hour);
      await _elapse(tester, const Duration(seconds: 31));

      expect(_engine(tester).state.stalled, isTrue);
      expect(inMini(find.text(DownloadWaitText.stalled)), findsOneWidget);
      for (final key in [downloadKeepWaitingKey, downloadStopWaitingKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }

      await tester.tap(find.byKey(downloadKeepWaitingKey));
      await _settle(tester);
      expect(_engine(tester).state.stalled, isFalse);
      expect(_engine(tester).state.status, PlaybackStatus.waiting);
      expect(find.byKey(downloadKeepWaitingKey), findsNothing);

      await _elapse(tester, const Duration(seconds: 31));
      expect(find.byKey(downloadStopWaitingKey), findsOneWidget);
      await tester.tap(find.byKey(downloadStopWaitingKey));
      await _settle(tester);
      expect(_engine(tester).state.status, PlaybackStatus.paused);
      expect(find.byKey(downloadStopWaitingKey), findsNothing);
    });

    testWidgets('the full-screen player shows the wait and the stall too, '
        'with the same actions', (tester) async {
      await startPlaying(tester);
      await _elapse(tester, _hour);
      await tester.tap(find.byKey(miniPlayerOpenKey));
      await tester.pumpAndSettle();

      expect(find.byKey(playerCloseKey), findsOneWidget);
      expect(find.text('Waiting for download…'), findsOneWidget);
      await _elapse(tester, const Duration(seconds: 31));
      expect(find.text(DownloadWaitText.stalled), findsOneWidget);
      expect(find.byKey(downloadKeepWaitingKey), findsOneWidget);
      expect(find.byKey(downloadStopWaitingKey), findsOneWidget);
    });

    testWidgets('cancelled while playing: the listener hears the complete '
        'files to their end, then "Download cancelled", with nothing to '
        'retry', (tester) async {
      await startPlaying(tester);
      source.failDownload(
        bookId,
        BookSourceException(
          BookSourceFailure.unknownBook,
          bookId,
          downloadStop: DownloadStop.cancelled,
        ),
      );
      await _settle(tester);
      // Still playing the file it has.
      expect(_engine(tester).state.status, PlaybackStatus.playing);
      expect(_engine(tester).state.error, isNull);
      expect(inMini(find.text('Download cancelled')), findsNothing);

      await _elapse(tester, _hour);
      await _settle(tester);

      final state = _engine(tester).state;
      expect(state.status, PlaybackStatus.error);
      expect(state.error?.downloadStop, DownloadStop.cancelled);
      expect(inMini(find.text('Download cancelled')), findsOneWidget);
      expect(find.byKey(miniPlayerRetryKey), findsNothing);
      expect(testPlayer.backend.status.isSounding, isFalse);
    });

    testWidgets('failed while playing: "Download needs attention" at the '
        'end of the files', (tester) async {
      await startPlaying(tester);
      source.failDownload(
        bookId,
        BookSourceException(
          BookSourceFailure.missingFiles,
          bookId,
          missingIndexes: const [1, 2],
          downloadStop: DownloadStop.failed,
        ),
      );
      await _elapse(tester, _hour);
      await _settle(tester);

      expect(_engine(tester).state.error?.downloadStop, DownloadStop.failed);
      expect(inMini(find.text('Download needs attention')), findsOneWidget);
    });

    testWidgets('a file that vanished because of the cancel is that cancel, '
        'not "a file is missing"', (tester) async {
      await startPlaying(tester, available: {0, 1});
      source.failDownload(
        bookId,
        BookSourceException(
          BookSourceFailure.unknownBook,
          bookId,
          downloadStop: DownloadStop.cancelled,
        ),
      );
      await _settle(tester);
      // The cancel deleted file 1 (the staged files go); the player reaches
      // it.
      testPlayer.backend.missingLocations.add(_staged(1));
      await _elapse(tester, _hour);
      await _settle(tester);

      final error = _engine(tester).state.error;
      expect(error?.downloadStop, DownloadStop.cancelled);
      expect(inMini(find.text('Download cancelled')), findsOneWidget);
      expect(find.byKey(miniPlayerRetryKey), findsNothing);
      expect(find.byKey(miniPlayerSkipFileKey), findsNothing);
    });

    testWidgets('hand-over to the library copy keeps the position, the play '
        'state and the backend: no reload', (tester) async {
      await startPlaying(tester, available: {0, 1});
      final backend = testPlayer.backend;
      await _elapse(tester, const Duration(minutes: 20));
      final before = _engine(tester).state.position;
      expect(before, const Duration(minutes: 20));

      // The library now holds the book at other locations.
      source
        ..add(_book(bookId, dir: 'library'), available: {0, 1, 2})
        ..setAvailable(bookId, {0, 1, 2});
      await _container(tester).read(downloadLibraryCommittedProvider)(bookId);
      await _settle(tester);

      final state = _engine(tester).state;
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, greaterThanOrEqualTo(before));
      expect(state.position, lessThan(before + const Duration(seconds: 5)));
      expect(backend.callsNamed('load'), hasLength(1), reason: 'no restart');
      final update = backend.callsNamed('updateSources').last;
      expect(
        [for (final s in update.args.first as List<BackendSource>) s.location],
        [for (var i = 0; i < 3; i++) '/downloads/e0/library/$i.mp3'],
      );
      expect(inMini(find.textContaining('moved to the library')), findsNothing);
    });

    testWidgets('a hand-over the player cannot make pauses it and says so', (
      tester,
    ) async {
      await startPlaying(tester, available: {0, 1});
      await _elapse(tester, const Duration(minutes: 20));
      // The library copy has another number of files: refused.
      source
        ..add(_book(bookId, files: 2, dir: 'library'), available: {0, 1})
        ..setAvailable(bookId, {0, 1});
      await _container(tester).read(downloadLibraryCommittedProvider)(bookId);
      await _settle(tester);
      await tester.pump();

      expect(_engine(tester).state.status, PlaybackStatus.paused);
      expect(
        inMini(find.text(DownloadPlaybackStrings.switchFailed)),
        findsOneWidget,
      );
    });
  });
}
