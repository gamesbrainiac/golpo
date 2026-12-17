/// Step definitions for the `audio-output` domain features (PLY-701, PLY-719).
/// Every step throws until the task named by its scenario's `@wip` tag implements
/// it: PLY-702 (output coordinator), PLY-703 (media controls), PLY-705 (route
/// mapping), PLY-707 (switching and automatic route changes), PLY-709 (Cast
/// session) and PLY-718 (Android output switcher). The scenarios use a
/// `FakeOutputRouteSource` and a `FakeCastClient` from
/// `package:golpo_core/playback/testing.dart`.
///
/// The step "the lock screen card is shown" is shared with
/// `playback-background` and defined in `playback_background_steps.dart`.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_media_session_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

/// Registers the steps of `features/audio-output` tagged `@domain`.
void registerAudioOutputSteps(StepRegistry registry) {
  // Supported outputs: AirPlay on Android (PLY-702).
  registry.define('the app runs on Android', (ctx, args) async {
    // A platform that reports an AirPlay device must still not list it.
    ctx['coordinator'] = DefaultOutputCoordinator(
      platform: OutputPlatform.android,
      local: FakeLocalOutputPort(const [
        LocalOutput(
          id: 'speaker',
          route: OutputRoute.phoneSpeaker,
          isCurrent: true,
        ),
        LocalOutput(
          id: 'tv',
          route: OutputRoute(kind: OutputKind.airPlay, name: 'TV'),
        ),
      ]),
    );
  });
  registry.define('the picker lists outputs', (ctx, args) async {
    await (ctx['coordinator']! as OutputCoordinator).start();
  });
  registry.define('no AirPlay output is offered', (ctx, args) async {
    final coordinator = ctx['coordinator']! as OutputCoordinator;
    expect(coordinator.choices, isNotEmpty);
    expect(
      coordinator.choices.map((c) => c.kind),
      isNot(contains(OutputKind.airPlay)),
    );
  });

  // Output indicator in the system media controls: Android (PLY-703). The iOS
  // lock-screen scenario waits for PLY-212.
  registry
    ..given('Android and audio plays on a Cast speaker named {string}', (
      ctx,
      args,
    ) async {
      final m = MediaSessionWorld.of(ctx);
      m.playback.defineBook([const Duration(minutes: 30)]);
      m
        ..platform = MediaSessionPlatform.android
        ..route = OutputRoute(kind: OutputKind.cast, name: args[0]! as String);
      await m.playback.play();
      expect(m.playback.state.status, PlaybackStatus.playing);
    })
    ..when('the media notification is shown', (ctx, args) {
      final m = MediaSessionWorld.of(ctx);
      m.controller();
      expect(m.port().notificationShown, isTrue);
    })
    ..then('it shows the speaker icon and not text alone', (ctx, args) {
      final output = MediaSessionWorld.of(ctx).port().item!.output;
      // The icon is chosen by the kind; the name only describes it.
      expect(output?.kind, OutputKind.cast);
      expect(output?.description, 'Kitchen');
      expect(output?.label, 'Output: Kitchen, Cast');
    });

  // Supported outputs: the kind of the output audio plays on (PLY-705; the
  // platform's device-type mapping is tested in the app's route observer).
  void connect(ScenarioContext ctx, OutputRoute route) {
    ctx['coordinator'] = DefaultOutputCoordinator(
      platform: OutputPlatform.android,
      local: FakeLocalOutputPort([
        const LocalOutput(id: 'speaker', route: OutputRoute.phoneSpeaker),
        LocalOutput(id: 'external', route: route, isCurrent: true),
      ]),
    );
  }

  registry.define('USB-C headphones are plugged in', (ctx, args) async {
    connect(ctx, const OutputRoute(kind: OutputKind.wiredHeadphones));
  });
  registry.define('AirPods are connected', (ctx, args) async {
    connect(
      ctx,
      const OutputRoute(kind: OutputKind.bluetooth, name: 'AirPods'),
    );
  });
  registry.define('a book plays', (ctx, args) async {
    await (ctx['coordinator']! as OutputCoordinator).start();
  });
  registry.define(
    'audio comes from the headphones and the output kind is headphones',
    (ctx, args) async {
      final current = (ctx['coordinator']! as OutputCoordinator).current;
      expect(current?.kind, OutputKind.wiredHeadphones);
      expect(current?.route.kind.displayName, 'Headphones');
    },
  );
  registry.define(
    'audio comes from the AirPods and the output kind is Bluetooth',
    (ctx, args) async {
      final current = (ctx['coordinator']! as OutputCoordinator).current;
      expect(current?.kind, OutputKind.bluetooth);
      expect(current?.route.name, 'AirPods');
    },
  );

  // Route selection on Android (PLY-718): the coordinator over a fake port
  // that stands in for the Kotlin system output switcher. What the platform
  // really does is in the app's output_switcher_test and the device checklist.
  void androidWith(
    ScenarioContext ctx, {
    required bool bluetoothCurrent,
    bool programmatic = true,
  }) {
    final port = FakeLocalOutputPort([
      LocalOutput(
        id: 'speaker',
        route: OutputRoute.phoneSpeaker,
        isCurrent: !bluetoothCurrent,
      ),
      LocalOutput(
        id: 'buds',
        route: const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
        isCurrent: bluetoothCurrent,
      ),
    ]);
    port.programmatic = programmatic;
    ctx['port'] = port;
    ctx['coordinator'] = DefaultOutputCoordinator(
      platform: OutputPlatform.android,
      local: port,
    );
  }

  registry
    ..given('the app runs on Android and a Bluetooth device is connected', (
      ctx,
      args,
    ) async {
      androidWith(ctx, bluetoothCurrent: false);
      await (ctx['coordinator']! as OutputCoordinator).start();
    })
    ..when('the user picks it in "Play on"', (ctx, args) async {
      ctx['outcome'] = await (ctx['coordinator']! as OutputCoordinator).select(
        '${OutputCoordinator.localPrefix}buds',
      );
    })
    ..then(
      'audio moves to it through the system output switcher or MediaRouter',
      (ctx, args) async {
        final coordinator = ctx['coordinator']! as OutputCoordinator;
        expect(ctx['outcome'], OutputSwitchOutcome.moved);
        expect((ctx['port']! as FakeLocalOutputPort).switches, ['buds']);
        expect(coordinator.current?.kind, OutputKind.bluetooth);
        expect(coordinator.current?.route.name, 'Buds');
      },
    )
    ..given('the app runs on Android and a Bluetooth output is current', (
      ctx,
      args,
    ) async {
      androidWith(ctx, bluetoothCurrent: true);
      final world = PlaybackWorld.of(ctx)
        ..defineBook([const Duration(hours: 1)]);
      await world.play();
      await world.seek(const Duration(minutes: 12));
      ctx['positionBefore'] = world.state.position;
      await (ctx['coordinator']! as OutputCoordinator).start();
      expect(
        (ctx['coordinator']! as OutputCoordinator).current?.kind,
        OutputKind.bluetooth,
      );
    })
    ..when('the user chooses the row for this device in "Play on"', (
      ctx,
      args,
    ) async {
      ctx['outcome'] = await (ctx['coordinator']! as OutputCoordinator).select(
        '${OutputCoordinator.localPrefix}speaker',
      );
    })
    ..then(
      "playback moves to the device's speaker, continues from the same position without pausing, and the Output control shows the phone kind",
      (ctx, args) async {
        final world = PlaybackWorld.of(ctx);
        expect(ctx['outcome'], OutputSwitchOutcome.moved);
        // The port moves audio only: the engine was not asked to pause or
        // seek (the real route change is not a "becoming noisy" signal; see
        // the app's DeliberateSwitchGuard tests).
        expect(world.state.status, PlaybackStatus.playing);
        expect(world.state.position, ctx['positionBefore']);
        expect(
          (ctx['coordinator']! as OutputCoordinator).current?.kind,
          OutputKind.phoneSpeaker,
        );
      },
    )
    ..given('the platform cannot route programmatically to the chosen device', (
      ctx,
      args,
    ) async {
      androidWith(ctx, bluetoothCurrent: false, programmatic: false);
      await (ctx['coordinator']! as OutputCoordinator).start();
    })
    ..when('the user picks it', (ctx, args) async {
      ctx['outcome'] = await (ctx['coordinator']! as OutputCoordinator).select(
        '${OutputCoordinator.localPrefix}buds',
      );
    })
    ..then('the system output switcher opens', (ctx, args) async {
      expect(ctx['outcome'], OutputSwitchOutcome.systemSwitcherOpened);
      // Nothing moved by itself: the listener picks in the system UI.
      expect(
        (ctx['coordinator']! as OutputCoordinator).current?.kind,
        OutputKind.phoneSpeaker,
      );
    });

  for (final text in [
    // Output indicator in the system media controls.
    'iOS and audio plays on a Bluetooth device',
    'it shows no output icon and the player still shows it',
    // Route selection on Android.
    // Switching outputs during playback.
    'a book plays at 1.5× at 12:00 on the speaker',
    'the user switches to AirPods',
    'playback continues from about 12:00 at 1.5× after a pause of at most one second',
    'playback is paused',
    'the user switches output',
    'it stays paused at the same position',
    // Automatic route changes.
    'a book plays on the speaker',
    'the user connects Bluetooth headphones that the platform routes to',
    'audio moves to them and the indicator updates',
    'a book plays on Bluetooth earbuds',
    'they disconnect',
    'playback pauses and nothing plays on the speaker',
    'a book plays on a Cast speaker',
    'the speaker is unplugged',
    'playback pauses on the phone at the last position and the picker shows the phone as current',
    // Remote playback to the end of the capability (PLY-719); each throws until the
    // task named by its scenario's @wip tag implements it.
    'a book plays on the phone at 20:00',
    'the user picks Cast speaker "Kitchen"',
    '"Kitchen" plays from about 20:00 and the phone is silent',
    'a book plays on an iPhone',
    'the user picks an AirPlay speaker in the system picker',
    'the speaker plays and Golpo shows it as the current output',
    'Android and a book plays on "Kitchen"',
    'the app is backgrounded',
    'playback continues and the controls stay available',
    'iOS and a book plays on an AirPlay speaker',
    'playback continues',
    'iOS and the user picks a Cast speaker',
    'the session starts',
    'a note says Golpo must stay open while casting',
    'iOS and a book was casting while the app was suspended and the session ended',
    'the user opens Golpo again',
    'the phone is the output, paused at the last position, with the message "Casting stopped while Golpo was in the background"',
    'a book plays on "Kitchen"',
    'the user drags the scrubber to 30:00',
    '"Kitchen" plays from 30:00',
    'a book plays on "Kitchen" for 10 seconds',
    'the phone process is killed',
    'the saved position is at most 5 seconds behind',
    'the receiver supports speed',
    'the user picks 1.5×',
    'the receiver plays at 1.5×',
    'the receiver clamps or ignores speed',
    'the user picks 3×',
    'the control shows the reported speed with the note "Limited by this device" and the chosen speed returns on the phone',
    'the user adds a bookmark and pauses from the lock screen',
    'the bookmark is stored at the remote position and "Kitchen" pauses',
    'the user presses the phone volume up button',
    'the volume of "Kitchen" rises and the phone\'s media volume does not change',
    'Wi-Fi drops for 10 seconds and returns',
    'Golpo shows "Reconnecting" and then resumes control of the same session',
    'Golpo cannot reach "Kitchen" for 30 seconds',
    'the time passes',
    'playback ends on the phone, paused at the last position, with an explanation',
    'a book plays on "Kitchen" at 45:10',
    'the user chooses "This phone" in the picker',
    'the receiver stops and the phone is current, paused at about 45:10',
    'another app takes over "Kitchen"',
    'the session ends',
    'Golpo shows the phone as the output, paused at the last position',
    'a local book is cast',
    'a request uses a path without the session token',
    'the server returns a not-found response',
    'a book was cast and the session ended',
    'the old URL is requested',
    'the request is refused and no listener remains',
    'a local book plays on "Kitchen"',
    'the phone leaves the Wi-Fi network',
    'playback pauses with the message "Phone is no longer on the same network" and resumes on rejoining',
    'a file format the receiver cannot play',
    'the user picks that receiver',
    'it is not started, the book stays on the phone and the message names the format',
    'playback paused 2 hours on "Kitchen" at 10:00',
    'playback restarts at 9:30',
    'volume boost is on and "Kitchen" is current',
    'the book plays',
    'no boost is applied, the setting stays on and the picker notes "Boost unavailable on this output"',
    'volume boost is on and an AirPlay speaker is current',
    'boost is applied',
    'the user last cast to "Kitchen"',
    'the picker opens and "Kitchen" is available',
    'it is listed first among Cast devices',
    'the last session was on "Kitchen"',
    'the app is launched',
    'playback starts on the phone route',
    'the user picks a speaker that has just gone offline',
    'the connection is attempted',
    '"Kitchen is not available" is shown and playback stays on the current output',
    'a Cast session cannot be established',
    'the attempt times out after 15 seconds',
    'an error with Retry is shown and playback continues where it was',
    '"Kitchen" is playing for another app',
    'a message says it is in use and the user can take over or cancel',
  ]) {
    registry.define(text, (ctx, args) {
      throw UnimplementedError(text);
    });
  }
}
