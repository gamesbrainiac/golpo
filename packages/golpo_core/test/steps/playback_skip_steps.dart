/// Steps of `features/playback-engine/skip-intervals.feature`.
library;

import 'playback_world.dart';
import 'registry.dart';

/// A book long enough to skip forward from "1:00:00".
void _ensureLongBook(PlaybackWorld world) {
  if (world.maybeEngine == null) {
    world.defineBook(const [Duration(hours: 2)]);
  }
}

/// Registers the steps of the skip interval scenarios.
void registerPlaybackSkipSteps(StepRegistry registry) {
  registry
    ..given('default playback settings', (ctx, args) {
      _ensureLongBook(PlaybackWorld.of(ctx));
    })
    ..given('the forward skip interval is set to {int} seconds', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      _ensureLongBook(world);
      await world.engine.setSkipForwardInterval(
        Duration(seconds: args[0]! as int),
      );
    })
    ..given('the position is {string}', (ctx, args) {
      return PlaybackWorld.of(ctx).seek(parseClock(args[0]! as String));
    })
    ..when('the user taps skip back', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      await world.engine.skipBack();
    })
    ..when('the user taps skip forward', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      await world.engine.skipForward();
    });
}
