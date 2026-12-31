/// Steps of `features/book-summaries/reading-a-summary-aloud.feature`.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// Registers the steps of reading a summary aloud.
void registerReadAloudSteps(StepRegistry registry) {
  final voices = Expando<FakeSystemVoice>();
  registry
    ..when('a summary is read aloud', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      final voice = voices[world] = FakeSystemVoice();
      final readAloud = ReadAloud(
        engine: world.engine,
        voice: voice,
        session: world.session,
      );
      addTearDown(readAloud.dispose);
      unawaited(readAloud.read('Jim finds a map.', language: 'en'));
      await pumpEventQueue();
    })
    ..then('the book pauses, and plays on when the summary ends', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      final voice = voices[world]!;
      expect(voice.spoken.single.pieces, ['Jim finds a map.']);
      expect(world.state.status, PlaybackStatus.paused);
      expect(world.backend.status.isSounding, isFalse);
      voice.end();
      await pumpEventQueue();
      expect(world.state.status, PlaybackStatus.playing);
      expect(world.backend.status.isSounding, isTrue);
    });
}
