// Device journey: a runaway plugin while a book plays (add-plugin-runtime task
// 2.14; plugin-sandbox spec, "Off-UI-thread execution").
//
// The whole app runs: a book plays, the Library list scrolls up and down, and
// plugins installed through the app's own installer run away one after the
// other: an endless loop, unbounded memory, two floods of host calls, and a
// worker wedged so that only a kill ends it. Before, between and after them
// the same scene without a runaway is measured (the CONTROL). Judged is the
// difference, because these are debug builds. The controls start once the app
// is warm (its code compiled, its pictures cached), and a runaway that its
// limit ends early is repeated until it has as many frames as a control: `support/smoothness.dart` says
// what is measured and `support/audio_probe.dart` where the position is from.
//
// Real on the device: the player (at volume zero), the sound output running
// empty as the player itself counts it, the frames on the display, the native
// sandbox and its limits (none is changed), installer, gateway, database.
// Not real: the wedged worker, a test seam that spins in Dart in place of a
// native call that never returns; audio focus and the media notification are
// left out, so what the listener plays in another app goes on.
//
// "busy core" is a plain isolate that only counts, with no plugin and none of
// the app's code in it: one busy processor core costs frames on a tablet,
// whoever keeps it busy, and a plugin may do that until its limit ends it.
// The frames of the runaways that compute are held against it; what they lose
// beyond that is lost by work of the app. `judgeRunaways` has the rules.
//
// Two checks at the end show that the measuring works on THIS device: the UI
// isolate is blocked on purpose, then the player's playback thread. If either
// goes unseen the journey fails, whatever the plugins did.
//
// What it cannot show: that the sound left the speaker; a gap under about
// 100 ms that never empties the output (a click); a fast release build's
// slow frames.
//
// On the host (`app/test/e2e/`) the player is a fake and the machine is
// shared, so the figures are printed and only the plugin side is judged. The
// listener leaves the long calls after some seconds there, instead of waiting
// for the 30 second deadline. On iOS the same file runs with the figures for
// frames judged and the sound "not measured" (no native probe yet).
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/updates/update_providers.dart'
    show updateReleasesRepoProvider;
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/audio_probe.dart';
import 'support/muted_player.dart';
import 'support/plugin_world.dart';
import 'support/runaway_plugins.dart';
import 'support/smoothness.dart';
import 'support/smoothness_meter.dart';

/// A real player, a real display and nothing else running: the figures count.
final bool _onDevice = onTestCopy || Platform.isIOS;

/// How long the listener waits for a search on the host; on the device the
/// app's own limits end every call.
const _patienceOnHost = Duration(seconds: 3);

const _bookLength = Duration(minutes: 10);
const _bookId = 'tone';

/// A quiet 220 Hz tone: 8 kHz, 16 bit, one channel.
Uint8List _tone(Duration length) {
  const rate = 8000;
  final samples = length.inSeconds * rate;
  final wav = ByteData(44 + samples * 2);
  void text(int at, String s) {
    for (var i = 0; i < 4; i++) {
      wav.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  wav.setUint32(4, 36 + samples * 2, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  wav
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  wav.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    final value = (sin(i * 2 * pi * 220 / rate) * 1000).round();
    wav.setInt16(44 + i * 2, value, Endian.little);
  }
  return wav.buffer.asUint8List();
}

/// Keeps one processor core busy until it is killed.
void _countForEver(Object? _) {
  for (var i = 0; ; i++) {
    if (i < 0) return;
  }
}

/// Completes when [isolate] has exited.
Future<void> _exitOf(Isolate isolate) async {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  await port.first;
}

void main() {
  testWidgets('a runaway plugin causes no audio gap and no dropped frames', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    HttpOverrides.global = null;
    // Frames as in the app: whenever something asks for one, in real time.
    final binding = tester.binding as LiveTestWidgetsFlutterBinding;
    final policy = binding.framePolicy;
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    addTearDown(() => binding.framePolicy = policy);

    final root = Directory.systemTemp.createTempSync('golpo-isolation-');
    addTearDown(() => root.deleteSync(recursive: true));
    final https = await HttpsHarness.start();
    addTearDown(https.close);
    final plugins = await isolationPlugins();
    final bookFolder = ImportLayout.bookDirectory(_bookId).value;
    File('${root.path}/$bookFolder/tone.wav')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_tone(_bookLength));

    final AudioBackend backend = _onDevice
        ? JustAudioBackend(
            createPlayer: () =>
                MutedPlayer(JustAudioPlayerPort(android: Platform.isAndroid)),
            configureSession: () async {},
          )
        : FakeAudioBackend(const SystemClock(), defaultDuration: _bookLength);
    late final LibraryDatabase database;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(themeStore()),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          updateReleasesRepoProvider.overrideWithValue(null),
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(root.path),
          ),
          libraryDatabaseProvider.overrideWith((ref) async {
            await ref.watch(firstFrameProvider.future);
            return database = await ref.read(libraryDatabaseOpenerProvider)(
              AppStorageRoot(root.path),
            );
          }),
          pluginHostBuilderProvider.overrideWith(
            (ref) =>
                (database, directory) => journeyPluginHost(
                  database: database,
                  root: directory,
                  https: https,
                  own: plugins,
                ),
          ),
          audioBackendProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(backend.dispose()));
            return backend;
          }),
          audioSessionPortProvider.overrideWithValue(null),
          mediaSessionConnectorProvider.overrideWithValue((_) async => null),
          notificationPermissionAskProvider.overrideWithValue(() async {}),
        ],
        child: const PluginHostStarter(child: GolpoApp()),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );

    // ---- a library to scroll, a book that plays, four plugins
    final repository = await container.read(libraryRepositoryProvider.future);
    await repository.createBook(
      NewBook(
        id: _bookId,
        title: 'A long tone',
        files: [
          NewBookFile(
            relativePath: 'tone.wav',
            durationMs: _bookLength.inMilliseconds,
          ),
        ],
      ),
    );
    for (var i = 1; i <= 80; i++) {
      await repository.createBook(NewBook(title: 'Book $i', author: 'Nobody'));
    }
    final handle = await container.read(pluginHostProvider.future);
    final host = (handle as PluginHostReady).host;
    expect(await host.installed.all(), hasLength(runawayIds.length + 3));

    final engine = await container.read(playbackEngineProvider.future);
    unawaited(container.read(playBookProvider)(_bookId));
    await until(
      tester,
      'two seconds are played',
      () => engine.state.position > const Duration(seconds: 2),
    );
    final AudioProbe probe = onTestCopy
        ? NativeAudioProbe()
        : EngineAudioProbe(engine);
    await probe.attach();
    await until(
      tester,
      'the list',
      () => find.byKey(libraryListKey).evaluate().isNotEmpty,
    );

    Future<GatewayResult<PluginSearchPage>> search(
      String plugin,
      String text, [
      CallCancellation? cancellation,
    ]) => host.gateway.search(
      plugin,
      PluginSearchQuery(text: text),
      cancellation: cancellation,
    );

    // The normal plugin answers all the time, in the control too.
    var answers = 0;
    Future<void> neighbourAnswers() async {
      final result = await search(neighbourId, 'q$answers');
      expect(
        result.valueOrNull?.items.single.title,
        'Answer to q$answers',
        reason: '$result',
      );
      answers++;
    }

    Future<void> whileNeighbourAnswers(Future<void> work) async {
      var working = true;
      final done = work.whenComplete(() => working = false);
      // Its error is the await's below.
      done.ignore();
      while (working) {
        await neighbourAnswers();
        await pause(const Duration(milliseconds: 500));
      }
      await done;
      await neighbourAnswers();
    }

    // Lets [plugin] run away and checks how that ends: the result, and with
    // [killed] that its worker is gone.
    Future<void> runAway(
      String plugin,
      String text,
      Set<PluginFaultReason> reasons, {
      required bool killed,
    }) async {
      final runtime = host.scheduler.runtimeForTesting(plugin)!;
      final leave = CallCancellation();
      final patience = _onDevice ? null : Timer(_patienceOnHost, leave.cancel);
      final call = search(plugin, text, leave);
      while (runtime.workerIsolate == null) {
        await pause(const Duration(milliseconds: 1));
      }
      final exit = _exitOf(runtime.workerIsolate!);
      final error = (await call).errorOrNull;
      patience?.cancel();
      if (leave.isCancelled) {
        expect(error?.code, GatewayErrorCode.cancelled, reason: '$error');
      } else {
        expect(error?.code, GatewayErrorCode.pluginFault, reason: '$error');
        expect(
          reasons.map((r) => r.wireName),
          contains(error!.reason),
          reason: '$error',
        );
      }
      debugPrint('ISOLATION $plugin ($text) ended: $error');
      if (killed) {
        await exit.timeout(
          pluginCancelGrace +
              pluginAbandonedWorkerKillDelay +
              const Duration(seconds: 10),
          onTimeout: () => fail('$text: the worker is still running'),
        );
        expect(runtime.abandonedWorkersRunning, 0);
      }
      expect(runtime.pendingHostRequests, 0);
      // The plugin itself is usable again: nothing of the runaway goes on.
      final again = await search(plugin, 'nothing');
      expect(again.valueOrNull?.items, isEmpty, reason: '$again');
    }

    // ---- measure
    final meter = SmoothnessMeter(
      tester,
      scrolling: find.byKey(libraryListKey),
      probe: probe,
      engine: engine,
    )..start();
    await pause(const Duration(seconds: 2));
    final controlTime = Duration(seconds: _onDevice ? 10 : 4);
    Future<Smoothness> control(String name) => meter.during(
      name,
      () => whileNeighbourAnswers(pause(controlTime)),
      atLeast: controlTime,
    );
    // Each copy may fault one time less than the app pauses a plugin for.
    var runs = 0;
    const perCopy = pluginFaultSuspendThreshold - 1;
    // The two floods come last and need one run each.
    final maxRuns = runawayIds.length * perCopy - 2;
    String nextCopy() => runawayIds[runs++ ~/ perCopy];

    Future<void> repeated(Future<void> Function() once) async {
      final watch = Stopwatch()..start();
      var times = 0;
      do {
        await once();
        times++;
      } while (watch.elapsed < controlTime && runs < maxRuns);
      debugPrint('ISOLATION ran away $times times');
    }

    Future<Smoothness> runaway(Runaway kind) => meter.during(
      kind.name,
      atLeast: controlTime,
      () => whileNeighbourAnswers(
        repeated(
          () => runAway(
            nextCopy(),
            kind.name,
            switch (kind) {
              Runaway.loop => const {PluginFaultReason.cpuLimit},
              Runaway.memory => const {PluginFaultReason.memoryLimit},
              // Whichever limit the flood meets first.
              Runaway.hostCalls || Runaway.hashing => const {
                PluginFaultReason.cpuLimit,
                PluginFaultReason.timeout,
              },
            },
            // A plugin stopped by the deadline keeps its worker (task 2.7).
            killed: kind == Runaway.loop || kind == Runaway.memory,
          ),
        ),
      ),
    );

    // Warm up: until ten seconds more make the scene no smoother.
    var warm = await control('warm-up 1');
    for (var i = 2; i <= (_onDevice ? 12 : 1); i++) {
      final next = await control('warm-up $i');
      final gained = warm.missedShare - next.missedShare;
      warm = next;
      if (i > 2 && gained < .01) break;
    }

    Future<Smoothness> busyCore(String name) async {
      final spinning = await Isolate.spawn(_countForEver, null);
      try {
        return await control(name);
      } finally {
        spinning.kill(priority: Isolate.immediate);
      }
    }

    final before = await control('control before');
    final busyBefore = await busyCore('busy core before');
    final measured = <String, Smoothness>{
      for (final kind in Runaway.values) kind.name: await runaway(kind),
    };
    host.scheduler
        .runtimeForTesting(wedgedId)!
        .stallNextWorkerForTesting(
          const WorkerStall(beforeCall: Duration(minutes: 5), spin: true),
        );
    measured['wedged worker'] = await meter.during(
      'wedged worker',
      () => whileNeighbourAnswers(
        runAway(wedgedId, 'nothing', const {
          PluginFaultReason.timeout,
        }, killed: true),
      ),
    );
    final busyAfter = await busyCore('busy core after');
    final after = await control('control after');
    await picture('scrolling');

    // ---- can this device's figures be believed?
    final frozen = await meter.during('UI blocked', () async {
      await pause(const Duration(seconds: 1));
      final watch = Stopwatch()..start();
      while (watch.elapsedMilliseconds < 600) {}
    });
    Smoothness? silent;
    if (probe.seesGaps) {
      silent = await meter.during('player blocked', () async {
        await pause(const Duration(seconds: 1));
        await probe.stall(const Duration(seconds: 2));
        await pause(const Duration(seconds: 4));
      }, mayStop: true);
    }
    await meter.stop();

    // ---- the player's buttons answer during a runaway
    final toggle = find.byKey(miniPlayerPlayPauseKey);
    var over = false;
    final busy = search(
      pausedId,
      Runaway.loop.name,
    ).whenComplete(() => over = true);
    await pause(const Duration(milliseconds: 200));
    await tester.tap(toggle);
    await until(
      tester,
      'pause',
      () => engine.state.status == PlaybackStatus.paused,
    );
    expect(over, isFalse, reason: 'paused while the plugin was running away');
    // The button has to become Play first.
    await pause(const Duration(milliseconds: 300));
    await tester.tap(toggle);
    await until(
      tester,
      'play',
      () => engine.state.status == PlaybackStatus.playing,
    );
    expect((await busy).errorOrNull?.code, GatewayErrorCode.pluginFault);

    // ---- five faults: the app pauses the plugin and says so
    for (var i = 1; i < pluginFaultSuspendThreshold; i++) {
      final error = (await search(pausedId, Runaway.memory.name)).errorOrNull;
      expect(error?.code, GatewayErrorCode.pluginFault, reason: '$error');
    }
    final refused = await search(pausedId, 'nothing');
    expect(refused.errorOrNull?.code, GatewayErrorCode.suspended);
    await neighbourAnswers();
    tester.element(find.byType(Scaffold).first).goNamed(pluginsRouteName);
    final paused = find.textContaining('Paused after repeated errors');
    await until(tester, 'the list says so', () => paused.evaluate().isNotEmpty);
    await picture('paused');

    // ---- the verdict, over everything at once
    final worse = [
      ...notComparable('the idle scene', (before, after)),
      ...notComparable('the busy core', (busyBefore, busyAfter)),
      ...judgeRunaways(
        measured,
        waiting: {Runaway.hostCalls.name},
        controls: (before, after),
        busyCores: (busyBefore, busyAfter),
      ),
    ];
    final problems = [
      ...meter.stops,
      if (frozen.longestInterval < const Duration(milliseconds: 500))
        'the measuring did not see the blocked UI: $frozen',
      if (silent != null &&
          (silent.audioLoss < const Duration(milliseconds: 500) ||
              silent.underruns == 0))
        'the measuring did not see the blocked player: $silent',
      if (_onDevice) ...worse,
    ];
    debugPrint(
      'ISOLATION sound ${probe.seesGaps ? 'measured' : 'NOT measured here'}',
    );
    if (!_onDevice) debugPrint('ISOLATION not judged on the host: $worse');
    debugPrint(
      'ISOLATION verdict: '
      '${problems.isEmpty ? 'no problem' : problems.join('; ')}',
    );
    expect(problems, isEmpty);

    // ---- close
    await tester.pumpWidget(const SizedBox.shrink());
    await pause(const Duration(seconds: 1));
    await database.close();
  });
}
