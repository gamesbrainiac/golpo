// Removing a plugin cancels its in-progress downloads (task 6.21 of
// add-plugin-runtime; owner decision of 2026-12-23). The first group runs the
// app's real download pipeline (the real manager and engine over an
// in-process range server, the plugin side scripted) behind
// `PluginActions.remove`; the second group draws the remove dialog over a
// scripted downloads controller.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io' show HttpOverrides;
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/downloads_harness.dart';
import '../../support/downloads_wiring_rig.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/range_file_server.dart';
import '../../support/shell_harness.dart';

/// The host behind the port: records what the plugin side had been asked at
/// the moment the removal started, and what the queue held.
final class _RecordingHost extends ScenarioHost {
  _RecordingHost(super.scenario, this.rig);

  final WiringRig rig;
  var removeStarted = false;
  int? callsAtRemoval;
  int? textCallsAtRemoval;
  List<DownloadEntry> queueAtRemoval = const [];
  bool fail = false;

  @override
  Future<RemoveOutcome> remove(String pluginId) async {
    removeStarted = true;
    callsAtRemoval = rig.plugins.calls.length;
    textCallsAtRemoval = rig.plugins.textCalls.length;
    queueAtRemoval = await rig.composition.store.queue();
    if (fail) return RemoveFailed(pluginId, 'files', 'disk');
    return Removed(
      pluginId,
      RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
    );
  }
}

void main() {
  group('the real download manager', () {
    late WiringRig rig;
    late _RecordingHost host;

    setUp(() async {
      // The widget binding answers every HTTP request with 400; the real
      // engine talks to the in-process range server.
      HttpOverrides.global = null;
      rig = await WiringRig.start();
      addTearDown(() => rig.close());
      host = _RecordingHost(PluginScenario(), rig);
      await rig.launch(
        extraOverrides: [pluginHostPortProvider.overrideWithValue(host)],
      );
    });

    /// A held (never finishing) download of [pluginId], queued directly.
    Future<String> hold(
      String name, {
      String pluginId = wiringPluginId,
      bool answers = true,
      bool refused = false,
    }) async {
      rig.server.files['$name.mp3'] = refused
          ? ServedFile(wiringAudio, refuseWith: 404, refusals: 99)
          : ServedFile(wiringAudio, holdAfter: 3000);
      final descriptor = DownloadDescriptor(
        files: [
          DownloadFile(
            url: rig.server.url('$name.mp3'),
            sizeBytes: wiringAudio.length,
            mimeType: 'audio/mpeg',
          ),
        ],
      );
      // The manager asks the plugin side for a fresh descriptor at start.
      if (answers) rig.plugins.answers[name] = DescriptorFetched(descriptor);
      final outcome = await rig.composition.manager.enqueue(
        DownloadRequest(
          pluginId: pluginId,
          itemId: name,
          title: name,
          kind: DownloadKind.audiobook,
          descriptor: descriptor,
        ),
      );
      return (outcome as EnqueueAccepted).record.entry.id;
    }

    Future<List<DownloadEntry>> queue() => rig.composition.store.queue();

    PluginActions actions() =>
        rig.container.read(pluginActionsProvider.notifier);

    test('zero in progress: nothing to cancel, wording unchanged', () async {
      expect(await actions().inProgressDownloads(wiringPluginId), 0);
      final outcome = await actions().remove(wiringPluginId);
      expect(outcome, isA<PluginRemoved>());
      expect(outcome.cancelledDownloads, 0);
      expect(removeOutcomeMessage('Mock Store', outcome), 'Removed Mock Store');
      expect(removeDownloadsSentence(0), isNull);
    });

    test(
      'one in progress is counted, cancelled, its partial file removed',
      () async {
        final id = await hold('one');
        await rig.itemsWhere((i) => i.any((e) => e.bytesDone >= 3000));
        expect(await actions().inProgressDownloads(wiringPluginId), 1);

        final outcome = await actions().remove(wiringPluginId);
        expect(outcome, isA<PluginRemoved>());
        expect(outcome.cancelledDownloads, 1);
        expect(
          removeOutcomeMessage('Mock Store', outcome),
          'Removed Mock Store. 1 download cancelled.',
        );
        expect(await queue(), isEmpty);
        expect(rig.stagedFilesLeft(), isEmpty);
        expect(
          await rig.composition.store.find(id),
          isNull,
          reason: 'no failed or retry row is left',
        );
        expect(host.queueAtRemoval, isEmpty);
      },
    );

    test('several in mixed states: queued, transferring, paused; another '
        "plugin's download and a finished book stay", () async {
      // A finished book first.
      rig.offer('done', 'done.mp3', wiringAudio);
      await rig.acquire('done', 'Done Book');
      await rig.entryIn('Done Book', DownloadEntryState.finished);

      final ids = [
        for (final n in ['a', 'b', 'c', 'd']) await hold(n),
      ];
      final other = await hold('other', pluginId: 'other-plugin');
      await rig.itemsWhere((i) => i.any((e) => e.bytesDone >= 3000));
      await rig.controller.pause(ids[0]);
      await pumpEventQueue();
      final states = {for (final e in await queue()) e.id: e.state};
      expect(states[ids[0]], DownloadEntryState.paused);
      expect(
        states.values.where((s) => s == DownloadEntryState.queued),
        isNotEmpty,
        reason: 'more downloads than slots leave some queued',
      );
      expect(await actions().inProgressDownloads(wiringPluginId), 4);

      final outcome = await actions().remove(wiringPluginId);
      expect(outcome.cancelledDownloads, 4);
      expect(
        removeOutcomeMessage('Mock Store', outcome),
        'Removed Mock Store. 4 downloads cancelled.',
      );
      final left = await queue();
      expect(
        {for (final e in left) e.title},
        {'Done Book', 'other'},
        reason: 'finished and other-plugin entries are untouched',
      );
      expect(left.firstWhere((e) => e.id == other).pluginId, 'other-plugin');
      expect(
        left.firstWhere((e) => e.title == 'Done Book').state,
        DownloadEntryState.finished,
      );
      expect(await rig.libraryBooks(), hasLength(1));
    });

    test('a needs-attention entry is counted and cancelled', () async {
      // The plugin answers "not found" at start: the entry needs attention.
      await hold('nope', refused: true);
      final states = await rig.itemsWhere(
        (i) => i.any((x) => x.entry.state == DownloadEntryState.needsAttention),
      );
      expect(states, isNotEmpty);
      final before = await actions().inProgressDownloads(wiringPluginId);
      final outcome = await actions().remove(wiringPluginId);
      expect(outcome.cancelledDownloads, before);
      expect(before, 1);
      expect(await queue(), isEmpty);
    });

    test('a text download is cancelled and the card returns to nothing '
        'downloading', () async {
      final repository = await rig.container.read(
        libraryRepositoryProvider.future,
      );
      final book = await repository.createBook(
        const NewBook(title: 'Dracula', author: 'Bram Stoker'),
      );
      rig.server.files['t.epub'] = ServedFile(wiringAudio, holdAfter: 2000);
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(
          TextDownloadDescriptor(
            file: TextDownloadFile(url: rig.server.url('t.epub')),
            format: TextFormat.epub,
          ),
        ),
      );
      final port = rig.container.read(linkTextPortProvider);
      await port.download(
        TextDownloadChoice(
          pluginId: wiringPluginId,
          itemId: 'g345',
          format: TextFormat.epub,
          bookId: book.id,
          bookTitle: 'Dracula',
        ),
      );
      expect(
        (await queue()).where((e) => e.kind == DownloadKind.text),
        hasLength(1),
      );
      final outcome = await actions().remove(wiringPluginId);
      expect(outcome.cancelledDownloads, 1);
      expect(await queue(), isEmpty);
    });

    test('an entry in the hand-over window stays and is not counted', () async {
      // Re-launch with a hand-off that waits.
      final handingOff = Completer<void>();
      final gate = Completer<void>();
      rig.interceptHandoff = (library) => (download) async {
        if (!handingOff.isCompleted) handingOff.complete();
        await gate.future;
        return library(download);
      };
      await rig.relaunch();
      rig.offer('late', 'late.mp3', wiringAudio);
      await rig.acquire('late', 'Late');
      await handingOff.future;
      expect(await actions().inProgressDownloads(wiringPluginId), 0);
      final outcome = await actions().remove(wiringPluginId);
      expect(outcome.cancelledDownloads, 0);
      gate.complete();
      await rig.entryIn('Late', DownloadEntryState.finished);
      expect(await rig.libraryBooks(), hasLength(1));
    });

    test(
      'a removal that fails after cancelling says so and keeps the plugin',
      () async {
        await hold('x');
        await hold('y');
        host.fail = true;
        final outcome = await actions().remove(wiringPluginId);
        expect(outcome, isA<PluginRemoveFailed>());
        expect(outcome.cancelledDownloads, 2);
        expect(
          removeFailedText('Mock Store', cancelled: outcome.cancelledDownloads),
          "Couldn't remove Mock Store. It is still installed. 2 downloads were "
          'cancelled. Try again.',
        );
        expect(
          removeFailedText('Mock Store', cancelled: 1),
          contains('1 download was cancelled.'),
        );
        expect(await queue(), isEmpty);
      },
    );

    test('no plugin call happens once the removal starts, and the downloads '
        'are gone by then', () async {
      await hold('p');
      await hold('q');
      await rig.itemsWhere((i) => i.any((e) => e.bytesDone >= 3000));
      await actions().remove(wiringPluginId);
      await pumpEventQueue();
      expect(host.removeStarted, isTrue);
      expect(
        host.queueAtRemoval.where((e) => e.pluginId == wiringPluginId),
        isEmpty,
        reason: 'cancelled BEFORE the plugin is removed',
      );
      expect(rig.plugins.calls.length, host.callsAtRemoval);
      expect(rig.plugins.textCalls.length, host.textCallsAtRemoval);
    });
  });

  group('the remove dialog', () {
    late FakeDownloadsController downloads;

    Future<void> open(WidgetTester tester, int inProgress) async {
      downloads = FakeDownloadsController();
      final s = pluginScenario;
      s.plugin('Mock Store');
      s.host.removeResult = Removed(
        'mock-store',
        RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
      );
      downloads.inProgress['mock-store'] = inProgress;
      await pumpGolpoApp(
        tester,
        location: detailLocationOf('Mock Store'),
        overrides: [
          ...s.overrides(),
          downloadsControllerProvider.overrideWithValue(downloads),
        ],
      );
      await tester.dragUntilVisible(
        find.byKey(detailRemoveKey),
        find.byKey(detailListKey),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(detailRemoveKey));
      await tester.pumpAndSettle();
    }

    testWidgets('none in progress: the wording is unchanged', (tester) async {
      await open(tester, 0);
      expect(find.byKey(removeDialogKey), findsOneWidget);
      expect(find.byKey(removeDownloadsKey), findsNothing);
    });

    testWidgets('one in progress: singular sentence', (tester) async {
      await open(tester, 1);
      expect(
        find.text(
          '1 download from this plugin is in progress and will be cancelled.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('several: count shown, cancelled on confirm, announced once', (
      tester,
    ) async {
      await open(tester, 3);
      expect(
        find.text(
          '3 downloads from this plugin are in progress and will be cancelled.',
        ),
        findsOneWidget,
      );
      await tester.pump(
        removeConfirmArmDelay + const Duration(milliseconds: 50),
      );
      await tester.tap(find.byKey(removeConfirmKey));
      await tester.pumpAndSettle();
      expect(downloads.calls, ['cancelAll:mock-store']);
      expect(
        find.text('Removed Mock Store. 3 downloads cancelled.'),
        findsOneWidget,
      );
    });

    testWidgets('a large text size on a narrow screen does not overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, 12);
      expect(tester.takeException(), isNull);
      expect(find.byKey(removeDownloadsKey), findsOneWidget);
    });

    testWidgets('Cancel on the dialog cancels nothing', (tester) async {
      await open(tester, 2);
      await tester.tap(find.byKey(removeCancelKey));
      await tester.pumpAndSettle();
      expect(downloads.calls, isEmpty);
      expect(downloads.inProgress['mock-store'], 2);
    });
  });
}
