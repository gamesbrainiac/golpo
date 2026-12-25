/// Steps of the preparing-entry scenarios of `features/downloads`
/// (`preparing-entry-rules.feature` and the restart scenario of
/// `preparing-rules.feature`; add-librivox-debrid design D15, task DBR-704):
/// the download step over the real download queue on a fake clock
/// ([PrepareWorld]).
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/prepare_world.dart';
import 'downloads_debrid_steps.dart' show prepareWorldOf;
import 'registry.dart';

/// Registers the preparing-entry steps.
void registerDownloadsPreparingEntrySteps(StepRegistry registry) {
  registry
    ..define('the entry of that title is shown as preparing', (
      ctx,
      args,
    ) async {
      final w = prepareWorldOf(ctx);
      await w.expectState(DownloadEntryState.preparing);
      final shown = AcquisitionDownload(
        w.enqueuer.statusOf(w.title)!,
        pluginName: w.title.pluginName,
      );
      expect(shown.outcome, isA<DownloadPreparing>());
      expect(shown.message, PreparingStrings.status);
    })
    ..define(
      'one getDownload call is made for that title at once, without a tap',
      (ctx, args) async {
        final w = prepareWorldOf(ctx);
        // The call came from the queue's own entry: nothing tapped.
        expect(w.port.calls, w.callsMark + 1);
      },
    )
    ..define('the next getDownload returns a descriptor the host accepts', (
      ctx,
      args,
    ) async {
      final w = prepareWorldOf(ctx)
        ..answer = StartDescriptorFetched(
          DownloadManagerRig.descriptor(slug: 'beacon', sizes: [1000, 2000]),
        );
      await w.pass(const Duration(seconds: 30));
    })
    ..define(
      'the preparing entry keeps its id and book id and is queued with its '
      'files',
      (ctx, args) async {
        final w = prepareWorldOf(ctx);
        final before = w.entryBefore!;
        final record = (await w.rig.store.find(before.id))!;
        expect(record.entry.bookId, before.bookId);
        expect(record.entry.state, isNot(DownloadEntryState.preparing));
        expect(record.files, hasLength(2));
        expect(
          record.files.map((f) => f.state).toSet(),
          {DownloadFileState.pending}
              .union(record.files.map((f) => f.state).toSet()),
        );
        expect({
          DownloadEntryState.queued,
          DownloadEntryState.active,
          DownloadEntryState.waiting,
        }, contains(record.entry.state));
        expect(w.outcome ?? w.enqueuer.statusOf(w.title), isNotNull);
      },
    )
    ..define('the queue holds one entry for that title', (ctx, args) async {
      expect(await prepareWorldOf(ctx).entriesOfTitle(), 1);
    })
    ..define('the download of that title is started again', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      w.markCalls();
      unawaited(w.start());
      await w.pump();
    })
    ..define('one poll runs for that title', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      // No second call was made by the second tap, and one wait is pending.
      expect(w.port.calls, w.callsMark);
      expect(w.clock.pendingTimers, 1);
    })
    ..define(
      'the app is opened again {int} minutes after the first preparing answer '
      'and getDownload still answers preparing',
      (ctx, args) async {
        final w = prepareWorldOf(ctx);
        await w.restartProcess(after: Duration(minutes: args[0]! as int));
      },
    )
    ..define('exactly one getDownload call is made after opening', (
      ctx,
      args,
    ) async {
      final w = prepareWorldOf(ctx);
      expect(w.port.calls, w.callsMark + 1);
      // No more waits: the entry stopped.
      expect(w.clock.pendingTimers, 0);
    })
    ..define('the entry needs attention with {string} and the fixes {string}, '
        '{string} and {string}', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.stateReason, prepareTooLongReason);
      expect(entry.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
      expect(args[0], DownloadStartStrings.takingLonger);
      // The fix `retry-plugin-settings` is "Try again" and "Plugin
      // settings"; every needs-attention row also offers "Remove".
      expect(args[1], PluginSettingsFixStrings.tryAgain);
      expect(args[2], PluginSettingsFixStrings.pluginSettings);
      expect(args[3], 'Remove');
      expect(w.enqueuer.statusOf(w.title), isA<DownloadPrepareTooLong>());
    })
    ..define('the preparing entry of {string} needs attention with {string}', (
      ctx,
      args,
    ) async {
      final w = prepareWorldOf(ctx);
      unawaited(w.start());
      await w.pump();
      await w.rememberEntry();
      // Past the cap: the next answer still says preparing.
      await w.pass(
        DownloadLimits.downloadPrepareCap + const Duration(minutes: 1),
        step: const Duration(seconds: 120),
      );
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(args[1], DownloadStartStrings.takingLonger);
      expect(w.clock.pendingTimers, 0);
    })
    ..define('{string} is chosen for that entry', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      expect(args[0], PluginSettingsFixStrings.tryAgain);
      w
        ..markCalls()
        ..entryBefore = await w.requireEntry();
      // "Try again" in the Downloads tab is the manager's retry.
      final done = await w.manager.retry(w.entryBefore!.id);
      expect(done, isA<ControlDone>());
      await w.pump();
    })
    ..define('the {int} minute cap starts again', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      final entry = await w.requireEntry();
      expect(entry.enqueuedAt, w.clock.now());
      expect(entry.enqueuedAt.isAfter(w.entryBefore!.enqueuedAt), isTrue);
      expect(DownloadLimits.downloadPrepareCap.inMinutes, args[0]);
      // Still waiting, not stopped: the cap has not been reached again.
      expect(entry.state, DownloadEntryState.preparing);
      expect(w.clock.pendingTimers, 1);
    })
    ..define('the next getDownload fails with {string}', (ctx, args) async {
      final w = prepareWorldOf(ctx)
        ..answer = StartDescriptorFailed(
          args[0]! as String,
          pluginHasAccount: false,
        );
      await w.pass(const Duration(seconds: 30));
    })
    ..define('the entry needs attention with the fixes {string} and {string}', (
      ctx,
      args,
    ) async {
      final w = prepareWorldOf(ctx);
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
      expect(args[0], PluginSettingsFixStrings.tryAgain);
      expect(args[1], PluginSettingsFixStrings.pluginSettings);
    })
    ..define('getDownload has been called again', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      expect(w.port.calls, greaterThan(w.callsMark));
    })
    ..define('the entry waits for Wi-Fi', (ctx, args) async {
      final w = prepareWorldOf(ctx);
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, WaitingReason.wifi.code);
    });
}
