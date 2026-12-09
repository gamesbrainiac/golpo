/// Steps of `features/playback-engine/missing-and-corrupt-files.feature`.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

PlaybackWorld _w(ScenarioContext ctx) => PlaybackWorld.of(ctx);

const _tenMinutes = Duration(minutes: 10);

/// A two-file book whose first file is gone from the library (the source
/// reports it missing) and whose listener is at the start.
Future<void> _deleteFirstFile(PlaybackWorld world) async {
  world
    ..defineBook(const [_tenMinutes, _tenMinutes])
    ..openFails = true;
  await world.store.savePosition(PlaybackWorld.bookId, 0);
  world.source.markMissing(PlaybackWorld.bookId, {0});
}

/// Steps for missing, unreadable and undecodable files.
void registerPlaybackErrorSteps(StepRegistry registry) {
  registry
    ..given('a book whose first file was deleted', (ctx, args) async {
      await _deleteFirstFile(_w(ctx));
    })
    ..given('the missing-file error is shown', (ctx, args) async {
      final world = _w(ctx);
      await _deleteFirstFile(world);
      await world.play();
      expect(
        world.state.status,
        PlaybackStatus.error,
        reason: '${world.state}',
      );
      expect(world.state.error!.kind, PlaybackErrorKind.missingFiles);
    })
    ..given('playback reaches a corrupt file {int} of {int}', (
      ctx,
      args,
    ) async {
      final world = _w(ctx);
      final number = args[0]! as int;
      world.defineBook(List.filled(args[1]! as int, _tenMinutes));
      await world.store.savePosition(
        PlaybackWorld.bookId,
        (_tenMinutes * (number - 1) - const Duration(seconds: 5))
            .inMilliseconds,
      );
      await world.play();
      await world.advance(const Duration(seconds: 6));
      expect(world.state.status, PlaybackStatus.playing);
      expect(world.state.fileIndex, number - 1);
      world.rememberedFile = number - 1;
    })
    ..when('decoding fails', (ctx, args) async {
      final world = _w(ctx);
      world.backend.injectError(
        BackendError(BackendErrorKind.decode, fileIndex: world.rememberedFile),
      );
      await world.advance(Duration.zero);
    })
    ..when('the file is restored', (ctx, args) async {
      final world = _w(ctx);
      world.source.markMissing(PlaybackWorld.bookId, {});
      world.backend.missingLocations.clear();
    })
    ..when('the user taps retry', (ctx, args) async {
      final world = _w(ctx);
      await world.engine.retry();
      await world.advance(Duration.zero);
    })
    ..then('an error naming the file appears', (ctx, args) {
      final world = _w(ctx);
      expect(world.state.status, PlaybackStatus.error);
      final error = world.state.error!;
      expect(error.fileIndex, 0);
      expect(error.fileName, '1.mp3');
      expect(error.actions, contains(PlaybackErrorAction.retry));
    })
    ..then('nothing plays', (ctx, args) {
      final world = _w(ctx);
      expect(world.state.isPlaying, isFalse);
      expect(world.backend.status.isSounding, isFalse);
      expect(world.backend.callsNamed('play'), isEmpty);
    })
    ..then('playback pauses with an error', (ctx, args) {
      final world = _w(ctx);
      expect(world.state.status, PlaybackStatus.error);
      expect(world.state.error!.kind, PlaybackErrorKind.decode);
      expect(world.backend.status.playing, isFalse);
    })
    ..then('the player offers to skip to file {int}', (ctx, args) {
      final error = _w(ctx).state.error!;
      expect(error.actions, contains(PlaybackErrorAction.skipFile));
      expect(error.fileIndex! + 2, args[0]);
    })
    ..then('playback starts', (ctx, args) {
      final world = _w(ctx);
      expect(world.state.status, PlaybackStatus.playing);
      expect(world.state.error, isNull);
      expect(world.backend.status.isSounding, isTrue);
    });
}
