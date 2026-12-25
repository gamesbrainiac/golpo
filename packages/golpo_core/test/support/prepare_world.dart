/// A download step for one title over the REAL download queue (a manager on
/// an in-memory database and a fake engine) with a fake clock: what the
/// preparing scenarios and tests of add-librivox-debrid design D15 share.
///
/// The enqueuer keeps its preparing entry in the queue; [restartProcess]
/// stands for the app being closed and opened again (new manager, new
/// enqueuer, the rows stay).
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import 'download_manager_rig.dart';

/// The device's network as the download step reads it.
final class RigOnline implements ConnectivityPort {
  const RigOnline(this._rig);

  final DownloadManagerRig _rig;

  @override
  bool get isOnline => _rig.connectivity.isOnline;
}

/// See the library documentation.
final class PrepareWorld {
  PrepareWorld(String pluginName, {FakeClock? clock})
    : title = PluginTitle(
        pluginId: 'org.golpo.${pluginName.toLowerCase()}',
        pluginName: pluginName,
        sourceId: 'beacon-second-reader',
      ),
      rig = DownloadManagerRig(clock: clock) {
    port = FakeDownloadDescriptorPort((_) async => answer);
    enqueuer = _make();
  }

  final PluginTitle title;
  final DownloadManagerRig rig;
  late final FakeDownloadDescriptorPort port;
  late AcquisitionEnqueuer enqueuer;

  /// What `getDownload` answers now: still preparing, 30 seconds.
  StartDescriptorResult answer = const StartDescriptorFailed(
    'rate-limited',
    retryAfterSeconds: 30,
    pluginHasAccount: false,
  );
  DownloadStartOutcome? outcome;

  /// `getDownload` calls when [markCalls] was last called.
  int callsMark = 0;

  /// The preparing entry as it was when [rememberEntry] was last called.
  DownloadEntry? entryBefore;

  FakeClock get clock => rig.clock;
  DownloadManager get manager => rig.manager;

  AcquisitionEnqueuer _make() => AcquisitionEnqueuer(
    descriptors: port,
    manager: DownloadManagerSink(rig.manager),
    preparing: ManagerPreparingEntries(rig.manager),
    connectivity: RigOnline(rig),
    onlineChanges: rig.connectivity.changes,
    pluginNameOf: (_) async => title.pluginName,
    clock: clock,
  );

  Future<DownloadStartOutcome> start() =>
      enqueuer.start(title, bookTitle: 'Beacon Second Reader');

  void markCalls() => callsMark = port.calls;

  /// Lets queued work (store writes, the step's continuations) finish.
  Future<void> pump() => pumpEventQueue(times: 200);

  /// Moves the fake clock by [by] in steps, letting the step run after each.
  Future<void> pass(
    Duration by, {
    Duration step = const Duration(seconds: 10),
  }) async {
    var left = by;
    while (left > Duration.zero) {
      final d = left < step ? left : step;
      clock.advance(d);
      await pump();
      left -= d;
    }
  }

  /// The title's open entry in the queue, or null.
  Future<DownloadEntry?> entry() async {
    final open = await rig.store.findOpenByTitle(
      title.pluginId,
      title.sourceId,
    );
    return open.isEmpty ? null : open.first;
  }

  Future<DownloadEntry> requireEntry() async =>
      (await entry()) ?? (throw StateError('The title has no queue entry'));

  Future<void> rememberEntry() async => entryBefore = await requireEntry();

  /// Entries of the title, finished or not.
  Future<int> entriesOfTitle() async => [
    for (final e in await rig.store.queue())
      if (e.pluginId == title.pluginId && e.itemId == title.sourceId) e,
  ].length;

  /// The app is closed (the process dies with its timers) and opened
  /// again after [after]: a new manager launches over the same rows and a
  /// new enqueuer resumes every preparing entry.
  ///
  /// [beforeResume] runs with the new enqueuer before it resumes the entries
  /// (a book screen that opens while the queue is still being read).
  Future<void> restartProcess({
    Duration after = Duration.zero,
    Future<void> Function(AcquisitionEnqueuer enqueuer)? beforeResume,
  }) async {
    clock.cancelAllTimers();
    enqueuer.dispose();
    await rig.kill();
    if (after > Duration.zero) clock.advance(after);
    markCalls();
    await rig.launch();
    enqueuer = _make();
    await beforeResume?.call(enqueuer);
    await enqueuer.resumePreparing();
    await pump();
  }

  /// The title's entry has this state.
  Future<void> expectState(DownloadEntryState state) async =>
      expect((await requireEntry()).state, state);

  void close() {
    enqueuer.dispose();
    unawaited(rig.close());
  }
}
