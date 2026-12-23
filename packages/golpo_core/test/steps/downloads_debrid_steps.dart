/// Step definitions for the `@domain` scenarios of the downloads delta of
/// `add-librivox-debrid` (the "Preparing download" rules, files whose address
/// carries a secret, and a refresh that changes a file's domain). The
/// preparing rules (DBR-202) are real; every step of a still-deferred
/// scenario fails until the task named by its `@wip` tag (DBR-204 to
/// DBR-207) implements it.
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of the debrid scenarios of `features/downloads`.
void registerDownloadsDebridSteps(StepRegistry registry) {
  void pending(String step) =>
      registry.define(step, (ctx, args) => _pending(step));

  // preparing-rules.feature (DBR-202): the enqueuer on a fake clock.
  registry
    ..define('a download step for {string} with a fake clock', (ctx, args) {
      ctx.state[_prepKey] = _PrepWorld(args[0]! as String);
    })
    ..define(
      'the first getDownload fails with {string} and no retryAfterSeconds',
      (ctx, args) {
        _prep(ctx).answer = StartDescriptorFailed(args[0]! as String);
      },
    )
    ..define('the download step runs', (ctx, args) async {
      final w = _prep(ctx);
      w.outcome = await w.start();
    })
    ..define('the download step ends with {string} and the action {string}', (
      ctx,
      args,
    ) {
      final w = _prep(ctx);
      final shown = AcquisitionDownload(
        w.outcome!,
        pluginName: w.title.pluginName,
      );
      expect(shown.message, contains(args[0]! as String));
      expect(shown.actionLabel, args[1]! as String);
      expect(w.clock.pendingTimers, 0);
    })
    ..define('getDownload is called once', (ctx, args) {
      expect(_prep(ctx).port.calls, 1);
    })
    ..define('the download step is showing {string}', (ctx, args) async {
      final w = _prep(ctx)
        ..answer = const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
        );
      unawaited(w.start());
      await pumpEventQueue();
      final shown = AcquisitionDownload(
        w.enqueuer.statusOf(w.title)!,
        pluginName: w.title.pluginName,
      );
      expect(shown.outcome, isA<DownloadPreparing>());
      expect(shown.message, args[0]! as String);
    })
    ..define('the app is closed and opened again', (ctx, args) async {
      final w = _prep(ctx)..restart();
      // Long past every wait and the cap.
      w.clock.advance(const Duration(hours: 2));
      await pumpEventQueue();
    })
    ..define(
      'no getDownload call is made for that title until the user taps {string}',
      (ctx, args) async {
        final w = _prep(ctx);
        expect(w.port.calls, w.callsAtRestart);
        expect(w.enqueuer.statusOf(w.title), isNull);
        w.answer = StartDescriptorFetched(
          DownloadManagerRig.descriptor(sizes: [1000]),
        );
        expect(await w.start(), isA<DownloadStarted>());
        expect(w.port.calls, w.callsAtRestart + 1);
        w.enqueuer.dispose();
      },
    );

  // secret-urls.feature (DBR-204, DBR-206, DBR-207)
  pending('a file URL on {string} carries the registered key of {string}');
  pending('that URL redirects to {string}');
  pending('the hop is refused with {string}');
  pending('no request reaches {string}');
  pending('the file fails as for any refused redirect');
  pending('the hop is followed');
  pending('a download whose file URLs carry a token');
  pending('the download is handed to the library');
  pending("no URL of it remains in the manager's memory");
  pending('no URL of it remains in the Android request store');
  pending('no URL of it remains in the iOS journal');
  pending('a second such download of another plugin');
  pending('the first download is cancelled');
  pending('the plugin of the second download is removed while it runs');
  pending("no URL of either remains in the manager's memory");
  pending('no URL of either remains in the Android request store');
  pending('a download whose file URL has {string}');
  pending(
    'the download succeeds, fails with 403, meets a refused redirect, '
    'and fails',
  );
  pending("the sentinel appears in none of the three engines' logs");
  pending(
    'the sentinel appears in neither the plugin activity log nor its export',
  );
  pending('the sentinel appears in none of the Downloads tab texts and labels');
  pending('the sentinel is not in a backup made afterwards');

  // refresh-domain-change.feature (DBR-205)
  pending(
    'files 1 to 4 are complete and file 5 is half downloaded from {string}',
  );
  pending('a refresh gives file 5 a URL on {string}');
  pending('file 5 starts again from byte 0');
  pending('files 1 to 4 stay complete');
}

const _prepKey = 'downloadsDebrid.prepare';

_PrepWorld _prep(ScenarioContext ctx) => ctx.state[_prepKey]! as _PrepWorld;

/// An [AcquisitionEnqueuer] of one title over a scripted `getDownload`.
final class _PrepWorld {
  _PrepWorld(String pluginName)
    : title = PluginTitle(
        pluginId: 'org.golpo.${pluginName.toLowerCase()}',
        pluginName: pluginName,
        sourceId: 'beacon-second-reader',
      ) {
    port = FakeDownloadDescriptorPort((_) async => answer);
    enqueuer = _make();
  }

  final PluginTitle title;
  final clock = FakeClock();
  final sink = FakeDownloadSink();
  late final FakeDownloadDescriptorPort port;
  late AcquisitionEnqueuer enqueuer;
  StartDescriptorResult answer = const StartDescriptorFailed('network');
  DownloadStartOutcome? outcome;
  int callsAtRestart = 0;

  AcquisitionEnqueuer _make() =>
      AcquisitionEnqueuer(descriptors: port, manager: sink, clock: clock);

  Future<DownloadStartOutcome> start() =>
      enqueuer.start(title, bookTitle: 'Beacon Second Reader');

  /// The process dies (its timers with it) and a new one starts: nothing of
  /// the old enqueuer survives.
  void restart() {
    clock.cancelAllTimers();
    enqueuer.dispose();
    enqueuer = _make();
    callsAtRestart = port.calls;
  }
}
