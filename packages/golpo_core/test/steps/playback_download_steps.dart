/// Steps of `features/playback-engine/play-while-downloading.feature`
/// (PLY-112): a real engine on the fakes, with the book source playing the
/// part of a download.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_storage_steps.dart' show deviceOfflineKey;
import 'playback_world.dart';
import 'registry.dart';

const _file = Duration(minutes: 10);
const _tail = Duration(seconds: 2);

PlaybackWorld _w(ScenarioContext ctx) => PlaybackWorld.of(ctx);

/// A three-file book of which only file 1 is complete, played into the end
/// of file 1 so the engine waits for file 2.
Future<void> _waitAtEndOfFirstFile(PlaybackWorld world) async {
  world.defineBook(const [_file, _file, _file], available: const {0});
  await world.ensureLoaded();
  await world.seek(_file - _tail);
  await world.engine.play();
  await world.advance(_tail * 2);
  expect(world.state.status, PlaybackStatus.waiting, reason: '${world.state}');
}

/// Registers the play-while-downloading steps.
void registerPlaybackDownloadSteps(StepRegistry registry) {
  registry
    ..given('a downloading book whose first file is complete', (ctx, args) {
      _w(ctx).defineBook(const [_file, _file, _file], available: const {0});
    })
    ..given('a downloading book with no complete file', (ctx, args) {
      _w(ctx).defineBook(const [_file, _file, _file], available: const {});
    })
    ..then('play is unavailable', (ctx, args) async {
      final world = _w(ctx);
      expect(world.state.canPlay, isFalse);
      expect(world.state.status, PlaybackStatus.ready);
      expect(world.state.isPlaying, isFalse);
      expect(world.backend.sources, isEmpty);
      await world.advance(const Duration(seconds: 5));
      expect(world.state.position, Duration.zero);
    })
    ..then('the book shows that it is downloading', (ctx, args) {
      final state = _w(ctx).state;
      expect(state.downloading, isTrue);
      expect(state.availability!.playableFiles, 0);
      // The length is known from the book's metadata.
      expect(state.total, _file * 3);
    })
    ..given(
      'playback reaches the end of the last complete file while the download '
      'continues',
      (ctx, args) => _waitAtEndOfFirstFile(_w(ctx)),
    )
    ..when('the next file is still incomplete', (ctx, args) {
      final state = _w(ctx).state;
      expect(state.availability!.files, isNot(contains(1)));
    })
    ..then('the player shows a waiting state', (ctx, args) async {
      final world = _w(ctx);
      expect(world.state.status, PlaybackStatus.waiting);
      expect(world.state.isPlaying, isTrue);
      expect(world.state.position, _file);
      expect(world.backend.status.isSounding, isFalse);
      await world.advance(const Duration(seconds: 5));
      expect(world.state.status, PlaybackStatus.waiting);
      expect(world.state.position, _file);
      expect((await world.store.load(PlaybackWorld.bookId))!.finished, false);
    })
    ..then('playback resumes automatically when the file completes', (
      ctx,
      args,
    ) async {
      final world = _w(ctx);
      world.source.setAvailable(PlaybackWorld.bookId, const {0, 1});
      await world.advance(Duration.zero);
      await world.advance(const Duration(seconds: 1));
      expect(world.state.status, PlaybackStatus.playing);
      expect(world.backend.currentIndex, 1);
      expect(world.state.position, _file + const Duration(seconds: 1));
    })
    ..given(
      'the player is waiting for a file',
      (ctx, args) => _waitAtEndOfFirstFile(_w(ctx)),
    )
    ..when('{int} seconds pass without progress', (ctx, args) async {
      // Offline, the fake download reports nothing.
      expect(ctx.state[deviceOfflineKey], isTrue);
      await _w(ctx).advance(Duration(seconds: args[0]! as int));
    })
    ..then('the player shows that the download is stalled', (ctx, args) {
      final state = _w(ctx).state;
      expect(state.status, PlaybackStatus.waiting);
      expect(state.stalled, isTrue);
    })
    ..then('the player offers to keep waiting or stop', (ctx, args) async {
      final world = _w(ctx);
      expect(world.state.waitingActions, const [
        WaitingAction.keepWaiting,
        WaitingAction.stop,
      ]);
      await world.engine.keepWaiting();
      expect(world.state.stalled, isFalse);
      expect(world.state.status, PlaybackStatus.waiting);
    });
}
