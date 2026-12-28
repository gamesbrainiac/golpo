/// Step definitions for "Local-only audio effects" and the AirPlay scenarios
/// of "Remote playback" (PLY-712): a real engine over a fake phone player. A
/// Cast speaker is the simulated receiver; AirPlay is a route of the phone's
/// own outputs, because the phone decodes the audio and the system carries it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/cast_session_world.dart';
import 'registry.dart';

CastWorld _w(ScenarioContext ctx) => CastWorld.of(ctx);

const _airPlay = LocalOutput(
  id: 'airplay',
  route: OutputRoute(kind: OutputKind.airPlay, name: 'Living Room'),
  isCurrent: true,
);

/// The phone's outputs with the AirPlay speaker the system now routes to.
const _onAirPlay = [
  LocalOutput(id: 'speaker', route: OutputRoute.phoneSpeaker, isCurrent: false),
  _airPlay,
];

void _expectAbout(Duration actual, Duration expected) => expect(
  (actual - expected).abs(),
  lessThanOrEqualTo(const Duration(seconds: 1)),
  reason: '$actual, expected about $expected',
);

/// Starts an iOS session: the picker's model over the phone's outputs, the
/// book playing on the phone.
Future<CastWorld> _playOnIPhone(ScenarioContext ctx) async {
  final w = _w(ctx);
  await w.playOnPhone();
  await w.openPicker(platform: OutputPlatform.ios);
  return w;
}

/// Registers the PLY-712 steps.
void registerAudioOutputEffectsSteps(StepRegistry registry) {
  registry
    // Smart rewind on every output.
    ..given('playback paused 2 hours on "Kitchen" at 10:00', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      await w.engine.pause();
      await w.settle();
      w.playback.clock.advance(const Duration(hours: 2));
      await w.settle();
      expect(w.state.status, PlaybackStatus.paused);
      _expectAbout(w.state.position, const Duration(minutes: 10));
    })
    // "the user resumes" is the shared step of the playback world.
    ..then('playback restarts at 9:30', (ctx, args) async {
      final w = _w(ctx);
      await w.settle();
      w.expectOnKitchen(playing: true);
      const expected = Duration(minutes: 9, seconds: 30);
      _expectAbout(w.speakerPosition, expected);
      _expectAbout(w.state.position, expected);
    })
    // Volume boost applies only where the phone decodes the audio.
    ..given('volume boost is on and "Kitchen" is current', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnPhone();
      await w.engine.setVolumeBoost(on: true);
      expect(w.phone.volume, PlaybackEngine.volumeBoostGain);
      await w.openPicker();
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.moved,
      );
      await w.settle();
      w.expectOnKitchen(playing: true);
      ctx['speakerVolume'] = w.receiver.volume;
    })
    ..when('the book plays', (ctx, args) async {
      final w = _w(ctx);
      await w.engine.play();
      await w.advance(const Duration(seconds: 10));
    })
    ..then(
      'no boost is applied, the setting stays on and the picker notes "Boost unavailable on this output"',
      (ctx, args) async {
        final w = _w(ctx)..expectOnKitchen(playing: true);
        // The speaker keeps its own volume: the phone's gain does not reach it.
        expect(w.receiver.volume, ctx['speakerVolume']);
        expect(w.receiver.volume, lessThanOrEqualTo(1));
        expect(w.engine.volumeBoost, isTrue);
        expect(await w.playback.settings.volumeBoost(), isTrue);
        expect(
          w.session.state.boostNote(boostOn: w.engine.volumeBoost),
          'Boost unavailable on this output',
        );
        // Back on the phone the boost is there again and the note is gone.
        expect(
          await w.coordinator.select('local:speaker'),
          OutputSwitchOutcome.moved,
        );
        await w.settle();
        expect(w.phone.volume, PlaybackEngine.volumeBoostGain);
        expect(w.session.state.boostNote(boostOn: true), isNull);
      },
    )
    ..given('volume boost is on and an AirPlay speaker is current', (
      ctx,
      args,
    ) async {
      final w = await _playOnIPhone(ctx);
      await w.engine.setVolumeBoost(on: true);
      w.port.outputsNow = _onAirPlay;
      await w.settle();
      expect(w.coordinator.current?.kind, OutputKind.airPlay);
    })
    ..then('boost is applied', (ctx, args) {
      final w = _w(ctx);
      expect(w.phone.volume, PlaybackEngine.volumeBoostGain);
      expect(w.session.state.boostNote(boostOn: true), isNull);
    })
    // AirPlay: a system route, so the phone keeps decoding and playing.
    ..given('a book plays on an iPhone', (ctx, args) async {
      final w = await _playOnIPhone(ctx);
      expect(w.coordinator.current?.kind, OutputKind.phoneSpeaker);
    })
    ..when('the user picks an AirPlay speaker in the system picker', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      // Golpo never selects the route itself on iOS; the system reports it.
      w.port.outputsNow = _onAirPlay;
      await w.settle();
    })
    ..then('the speaker plays and Golpo shows it as the current output', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      final current = w.coordinator.current;
      expect(current?.kind, OutputKind.airPlay);
      expect(current?.route.name, 'Living Room');
      expect(w.coordinator.choices.map((c) => c.isCurrent), [true, false]);
      expect(w.port.switches, isEmpty);
      // The phone's player carries the audio to the route, without a pause.
      expect(w.state.status, PlaybackStatus.playing);
      expect(w.phone.status.isSounding, isTrue);
      expect(w.session.state.isRemote, isFalse);
    })
    ..given('iOS and a book plays on an AirPlay speaker', (ctx, args) async {
      final w = await _playOnIPhone(ctx);
      w.port.outputsNow = _onAirPlay;
      await w.settle();
      expect(w.coordinator.current?.kind, OutputKind.airPlay);
    })
    ..then('playback continues', (ctx, args) {
      final w = _w(ctx);
      expect(w.state.status, PlaybackStatus.playing);
      expect(w.phone.status.isSounding, isTrue);
      expect(w.coordinator.current?.kind, OutputKind.airPlay);
      // The picker is gone with the UI; a minute of audio went by.
      expect(w.state.position, greaterThan(const Duration(seconds: 50)));
    });
}
