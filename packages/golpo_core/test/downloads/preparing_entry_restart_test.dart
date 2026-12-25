// A preparing download across a restart of the app (add-librivox-debrid task
// 7.4; design D15): the queue keeps the entry, the download step resumes it
// with one call at once, the cap counts from the entry's `enqueued_at` also
// while the app was closed, and nothing else in the queue touches it.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/prepare_world.dart';

void main() {
  late PrepareWorld w;

  setUp(() async {
    w = PrepareWorld('LibriVox');
    addTearDown(w.close);
    unawaited(w.start());
    await w.pump();
    await w.rememberEntry();
  });

  test('the entry survives and is asked once at once', () async {
    expect(w.port.calls, 1);
    await w.restartProcess(after: const Duration(minutes: 2));
    final entry = await w.requireEntry();
    expect(entry.id, w.entryBefore!.id);
    expect(entry.state, DownloadEntryState.preparing);
    expect(entry.enqueuedAt, w.entryBefore!.enqueuedAt);
    expect(w.port.calls, w.callsMark + 1);
    expect(w.enqueuer.statusOf(w.title), isA<DownloadPreparing>());
    // Then at the plugin's own wait, as before the restart.
    await w.pass(const Duration(seconds: 30));
    expect(w.port.calls, w.callsMark + 2);
    expect(await w.entriesOfTitle(), 1);
  });

  test('the cap counts from the first answer, also across a restart', () async {
    await w.restartProcess(after: const Duration(minutes: 31));
    // One call still goes out (the item may be ready) ...
    expect(w.port.calls, w.callsMark + 1);
    // ... and a source that still says "preparing" is too long.
    final entry = await w.requireEntry();
    expect(entry.state, DownloadEntryState.needsAttention);
    expect(entry.stateReason, prepareTooLongReason);
    expect(entry.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
    expect(w.enqueuer.statusOf(w.title), isA<DownloadPrepareTooLong>());
    expect(w.clock.pendingTimers, 0);
  });

  test(
    'past the cap while closed, a ready item still becomes a download',
    () async {
      w.answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000]),
      );
      await w.restartProcess(after: const Duration(minutes: 45));
      final record = (await w.rig.store.find(w.entryBefore!.id))!;
      expect(record.entry.bookId, w.entryBefore!.bookId);
      expect(record.entry.state, isNot(DownloadEntryState.preparing));
      expect(record.files, hasLength(1));
      expect(await w.entriesOfTitle(), 1);
    },
  );

  test('the launch, the scheduler and the queue leave it alone', () async {
    await w.restartProcess(after: const Duration(minutes: 1));
    expect(w.rig.engine.started, isEmpty);
    expect((await w.requireEntry()).state, DownloadEntryState.preparing);
    final other = await w.rig.enqueue('Other', files: 1);
    expect(other, isA<EnqueueAccepted>());
    expect(w.rig.engine.started, hasLength(1));
    expect(w.rig.engine.started.single.entryId, w.rig.idOf('Other'));
    expect((await w.requireEntry()).state, DownloadEntryState.preparing);
    // It counts as in progress for a plugin's removal.
    expect(await w.manager.inProgressCountFor(w.title.pluginId), 1);
  });

  test('removing the plugin removes it and ends its poll', () async {
    await w.restartProcess(after: const Duration(minutes: 1));
    final report = await w.manager.cancelAllFor(w.title.pluginId);
    expect(report.cancelled, 1);
    expect(await w.entry(), isNull);
    final calls = w.port.calls;
    await w.pass(
      const Duration(minutes: 10),
      step: const Duration(seconds: 30),
    );
    expect(w.port.calls, calls, reason: 'no call after the entry is gone');
    expect(w.enqueuer.statusOf(w.title), isNull);
  });

  test('offline at start: no call until the network is back', () async {
    w.rig.connectivity.kind = NetworkKind.offline;
    await w.restartProcess(after: const Duration(minutes: 1));
    expect(w.port.calls, w.callsMark);
    await w.pass(const Duration(minutes: 2), step: const Duration(seconds: 30));
    expect(w.port.calls, w.callsMark);
    w.rig.connectivity.kind = NetworkKind.cellular;
    await w.pump();
    expect(w.port.calls, w.callsMark + 1, reason: 'once, as it returns');
    expect((await w.requireEntry()).state, DownloadEntryState.preparing);
  });
}
