/// Step definitions for the Cast session (PLY-709): a real engine, session and
/// coordinator over a fake Cast client and a simulated receiver (see
/// `CastWorld`). No Cast hardware is involved.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/cast_session_world.dart';
import 'playback_media_session_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

CastWorld _w(ScenarioContext ctx) => CastWorld.of(ctx);

const _second = Duration(seconds: 1);

void _expectAbout(Duration actual, Duration expected) => expect(
  (actual - expected).abs(),
  lessThanOrEqualTo(_second),
  reason: '$actual, expected about $expected',
);

/// Registers the steps of the Cast session.
void registerAudioOutputCastSteps(StepRegistry registry) {
  // Remote playback.
  registry
    ..given('a book plays on the phone at 20:00', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnPhone(const Duration(minutes: 20));
      await w.openPicker();
    })
    ..when('the user picks Cast speaker "Kitchen"', (ctx, args) async {
      final w = _w(ctx);
      final row = w.coordinator.choices.singleWhere(
        (c) => c.route.name == 'Kitchen',
      );
      expect(await w.coordinator.select(row.id), OutputSwitchOutcome.moved);
      await w.settle();
    })
    ..then('"Kitchen" plays from about 20:00 and the phone is silent', (
      ctx,
      args,
    ) async {
      final w = _w(ctx)..expectOnKitchen(playing: true);
      _expectAbout(w.speakerPosition, const Duration(minutes: 20));
      _expectAbout(w.state.position, const Duration(minutes: 20));
      await w.advance(const Duration(seconds: 10));
      w.expectOnKitchen(playing: true);
      _expectAbout(w.state.position, const Duration(minutes: 20, seconds: 10));
    })
    ..given('Android and a book plays on "Kitchen"', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 5));
      final m = MediaSessionWorld.of(ctx)
        ..platform = MediaSessionPlatform.android
        ..route = w.coordinator.current!.route;
      m.controller();
    })
    ..when('the app is backgrounded', (ctx, args) async {
      final w = _w(ctx);
      // The picker is gone with the UI; the session is not.
      await w.coordinator.dispose();
      await w.engine.onAppPaused();
      await w.advance(const Duration(minutes: 1));
    })
    ..then('playback continues and the controls stay available', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      final m = MediaSessionWorld.of(ctx);
      expect(w.receiver.isPlaying, isTrue);
      expect(w.state.status, PlaybackStatus.playing);
      _expectAbout(w.state.position, const Duration(minutes: 6));
      expect(m.port().notificationShown, isTrue);
      await m.controller().handle(MediaSessionCommand.pause);
      expect(w.receiver.isPlaying, isFalse);
      await m.controller().handle(MediaSessionCommand.play);
      expect(w.receiver.isPlaying, isTrue);
      expect(w.phone.status.playing, isFalse);
    });

  // Controls on remote outputs.
  registry
    ..given(
      'a book plays on "Kitchen"',
      (ctx, args) => _w(ctx).playOnKitchen(const Duration(minutes: 10)),
    )
    ..when(
      'the user drags the scrubber to 30:00',
      (ctx, args) => _w(ctx).playback.seek(const Duration(minutes: 30)),
    )
    ..then('"Kitchen" plays from 30:00', (ctx, args) {
      final w = _w(ctx)..expectOnKitchen(playing: true);
      expect(w.speakerPosition, const Duration(minutes: 30));
      expect(w.state.position, const Duration(minutes: 30));
    })
    ..given('a book plays on "Kitchen" for 10 seconds', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      await w.advance(const Duration(seconds: 10));
    })
    ..when('the phone process is killed', (ctx, args) {
      final w = _w(ctx);
      w.playback
        ..remembered = w.speakerPosition
        ..crash();
    })
    ..then('the saved position is at most 5 seconds behind', (ctx, args) async {
      final playback = _w(ctx).playback;
      final saved = await playback.store.load(PlaybackWorld.bookId);
      final behind =
          playback.remembered! - Duration(milliseconds: saved!.positionMs);
      expect(behind, lessThanOrEqualTo(const Duration(seconds: 5)));
      expect(behind, greaterThanOrEqualTo(Duration.zero));
    })
    ..given('the receiver supports speed', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen();
      expect(w.receiver.maxRate, greaterThanOrEqualTo(1.5));
    })
    ..when('the user picks 1.5×', (ctx, args) async {
      final w = _w(ctx);
      await w.engine.setSpeed(1.5);
      await w.settle();
    })
    ..then('the receiver plays at 1.5×', (ctx, args) async {
      final w = _w(ctx)..expectOnKitchen(playing: true);
      expect(w.receiver.rate, 1.5);
      expect(w.session.state.shownSpeed(w.state.speed), 1.5);
      expect(w.session.state.speedNote(w.state.speed), isNull);
      final from = w.state.position;
      await w.advance(const Duration(seconds: 10));
      _expectAbout(w.state.position, from + const Duration(seconds: 15));
    })
    ..given(
      'the receiver clamps or ignores speed',
      (ctx, args) => CastWorld.of(ctx, maxRate: 2).playOnKitchen(),
    )
    ..when('the user picks 3×', (ctx, args) async {
      final w = _w(ctx);
      await w.engine.setSpeed(3);
      await w.settle();
    })
    ..then(
      'the control shows the reported speed with the note "Limited by this device" and the chosen speed returns on the phone',
      (ctx, args) async {
        final w = _w(ctx);
        expect(w.session.state.shownSpeed(w.state.speed), 2);
        expect(
          w.session.state.speedNote(w.state.speed),
          'Limited by this device',
        );
        // The position follows the speed the receiver really plays at.
        final from = w.state.position;
        await w.advance(const Duration(seconds: 10));
        _expectAbout(w.state.position, from + const Duration(seconds: 20));
        await w.coordinator.select('local:speaker');
        await w.settle();
        expect(w.session.state.shownSpeed(w.state.speed), 3);
        expect(w.session.state.speedNote(w.state.speed), isNull);
        expect(w.phone.speed, 3);
      },
    )
    ..when('the user adds a bookmark and pauses from the lock screen', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      await w.advance(const Duration(seconds: 7));
      final m = MediaSessionWorld.of(ctx)
        ..platform = MediaSessionPlatform.android
        ..bookmarks = true
        ..route = w.coordinator.current!.route;
      w.playback.remembered = w.speakerPosition;
      await m.controller().handle(MediaSessionCommand.addBookmark);
      await m.controller().handle(MediaSessionCommand.pause);
      await w.settle();
    })
    ..then(
      'the bookmark is stored at the remote position and "Kitchen" pauses',
      (ctx, args) async {
        final w = _w(ctx)..expectOnKitchen(playing: false);
        final saved = await MediaSessionWorld.of(ctx).bookmarkService
            .list(PlaybackWorld.bookId);
        _expectAbout(
          Duration(milliseconds: saved.single.positionMs),
          w.playback.remembered!,
        );
      },
    );

  // Remote volume and reconnection.
  registry
    ..when('the user presses the phone volume up button', (ctx, args) async {
      final w = _w(ctx);
      ctx['volumeBefore'] = w.receiver.volume;
      ctx['volumeTaken'] = w.session.handleVolumeButton(up: true);
      await w.settle();
    })
    ..then(
      'the volume of "Kitchen" rises and the phone\'s media volume does not change',
      (ctx, args) {
        final w = _w(ctx);
        expect(w.receiver.volume, greaterThan(ctx['volumeBefore']! as double));
        expect(w.session.state.volume, w.receiver.volume);
        // Taken by the session: the app must not pass the press on to the
        // system, which is what would change the phone's media volume.
        expect(ctx['volumeTaken'], isTrue);
      },
    )
    ..when('Wi-Fi drops for 10 seconds and returns', (ctx, args) async {
      final w = _w(ctx);
      w.client.dropConnection();
      await w.advance(const Duration(seconds: 10));
      ctx['whileDropped'] = w.session.state;
      w.client.restoreConnection();
      await w.settle();
    })
    ..then(
      'Golpo shows "Reconnecting" and then resumes control of the same session',
      (ctx, args) async {
        final w = _w(ctx);
        final dropped = ctx['whileDropped']! as RemoteSessionState;
        expect(dropped.statusText, 'Reconnecting');
        expect(dropped.device, kitchen);
        w.expectOnKitchen(playing: true);
        expect(w.session.state.statusText, isNull);
        _expectAbout(w.state.position, w.speakerPosition);
        expect(w.client.calls.where((c) => c.startsWith('connect')), [
          'connect:kitchen',
        ]);
        await w.playback.pause();
        w.expectOnKitchen(playing: false);
      },
    )
    ..given('Golpo cannot reach "Kitchen" for 30 seconds', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      w.client.dropConnection();
      await w.advance(const Duration(seconds: 29));
      expect(w.session.state.phase, RemoteSessionPhase.reconnecting);
    })
    ..when('the time passes', (ctx, args) => _w(ctx).advance(_second))
    ..then(
      'playback ends on the phone, paused at the last position, with an explanation',
      (ctx, args) async {
        final w = _w(ctx);
        expect(
          w.session.state.lastEnd?.message,
          contains('lost the connection to Kitchen'),
        );
        await w.expectPausedOnPhone(const Duration(minutes: 10));
      },
    );

  // Ending a remote session, and the lost speaker.
  const at4510 = Duration(minutes: 45, seconds: 10);
  registry
    ..given(
      'a book plays on "Kitchen" at 45:10',
      (ctx, args) => _w(ctx).playOnKitchen(at4510),
    )
    ..when('the user chooses "This phone" in the picker', (ctx, args) async {
      final w = _w(ctx);
      expect(
        await w.coordinator.select('local:speaker'),
        OutputSwitchOutcome.moved,
      );
      await w.settle();
    })
    ..then(
      'the receiver stops and the phone is current, paused at about 45:10',
      (ctx, args) async {
        final w = _w(ctx);
        expect(w.receiver.isPlaying, isFalse);
        expect(w.client.connected, isNull);
        await w.expectPausedOnPhone(at4510);
      },
    )
    ..given('another app takes over "Kitchen"', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      await w.advance(const Duration(seconds: 5));
      w.playback.remembered = w.speakerPosition;
    })
    ..when('the session ends', (ctx, args) async {
      final w = _w(ctx);
      w.client.endSession();
      await w.settle();
    })
    ..then('Golpo shows the phone as the output, paused at the last position', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      await w.expectPausedOnPhone(w.playback.remembered!);
    })
    ..given('a book plays on a Cast speaker', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      await w.advance(const Duration(seconds: 5));
      w.playback.remembered = w.speakerPosition;
    })
    ..when('the speaker is unplugged', (ctx, args) async {
      final w = _w(ctx);
      w.client.removeDevice('kitchen');
      await w.settle();
      await w.loss.idle;
    })
    ..then(
      'playback pauses on the phone at the last position and the picker shows the phone as current',
      (ctx, args) async {
        final w = _w(ctx);
        expect(
          w.coordinator.choices.map((c) => c.id),
          isNot(contains('remote:kitchen')),
        );
        await w.expectPausedOnPhone(w.playback.remembered!);
      },
    );

  // Remember the last output.
  registry
    ..given('the last session was on "Kitchen"', (ctx, args) async {
      final w = _w(ctx);
      await w.playOnKitchen(const Duration(minutes: 10));
      await w.session.end();
      await w.settle();
    })
    ..when('the app is launched', (ctx, args) async {
      final w = _w(ctx);
      await w.playback.restart();
      w.client.calls.clear();
      await w.openPicker();
      await w.playback.play();
    })
    ..then('playback starts on the phone route', (ctx, args) async {
      final w = _w(ctx);
      await w.settle();
      expect(w.phone.status.isSounding, isTrue);
      expect(w.coordinator.current?.kind, OutputKind.phoneSpeaker);
      expect(w.receiver.isPlaying, isFalse);
      expect(w.client.calls, isEmpty);
      _expectAbout(w.state.position, const Duration(minutes: 10));
    });
}
