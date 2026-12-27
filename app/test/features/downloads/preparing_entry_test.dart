// A preparing download in the Downloads tab (task 7.4 of
// add-librivox-debrid; design D15): the fixed host sentences with the
// provider and its progress, the bar, the time waited, Cancel without a
// dialog, the stopped state after the 30 minutes, the polite announcement
// once, 44 pt targets, and no overflow at 200% text on a 320 pt phone and in
// landscape, in both themes.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_announcements.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/preparing_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_a11y_harness.dart';
import '../../support/downloads_harness.dart';
import '../../theme/font_loader.dart';

int _n = 0;

const _stopped = PreparingDetail(
  provider: 'TorBox',
  progress: 0.936085,
  stage: PreparingStage.queued,
);
const _stoppedLine =
    'Sent to TorBox. Stopped at 93%: nobody is sharing the rest of the files '
    'right now.';
const _standstill =
    'Nothing has changed for a while. You can keep waiting, cancel, or change '
    'where LibriVox downloads from in its settings.';

DownloadItem _item(
  DownloadsScenario s, {
  String title = 'Dracula',
  PreparingDetail? detail,
  Duration waited = Duration.zero,
  DownloadEntryState state = DownloadEntryState.preparing,
  String? reason,
  String? fix,
  Duration? unchangedFor = Duration.zero,
}) {
  final at = s.clock.now();
  final n = _n++;
  return DownloadItem(
    entry: DownloadEntry(
      id: 'prep-$n',
      kind: DownloadKind.audiobook,
      bookId: 'book-$n',
      pluginId: 'org.golpo.librivox',
      itemId: 'item-$n',
      title: title,
      state: state,
      stateReason: reason,
      attentionFix: fix,
      queueOrder: n,
      cellularOnce: false,
      metadataJson: PreparingMetadata.encode(
        detail,
        figureSince: unchangedFor == null ? null : at.subtract(unchangedFor),
      ),
      enqueuedAt: at.subtract(waited),
      updatedAt: at,
    ),
    bytesDone: 0,
    totalBytes: 0,
    sampledAt: at,
    sourceName: 'LibriVox',
  );
}

Future<void> _open(
  WidgetTester tester,
  List<DownloadItem> items, {
  bool dark = false,
  double scale = 1,
  Size size = const Size(400, 1200),
  bool offline = false,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  useDevice(tester, phone, textScale: scale, size: size);
  await openDownloadsTab(
    tester,
    extraOverrides: [
      preparingOfflineProvider.overrideWith((ref) => Stream.value(offline)),
    ],
  );
  downloadsScenario.controller.set(items);
  // The bar animates: bounded pumps, never a settle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  // The network state arrives from a stream, one frame later.
  await tester.pump(const Duration(seconds: 1));
}

LinearProgressIndicator _bar(WidgetTester tester, DownloadItem item) => tester
    .widget<LinearProgressIndicator>(find.byKey(preparingProgressKey(item.id)));

void main() {
  setUpAll(loadGolpoFonts);

  group('the fixed sentences', () {
    final cases = <(String, PreparingDetail?, String)>[
      (
        'provider and progress',
        const PreparingDetail(provider: 'Premiumize', progress: 0.42),
        'Sent to Premiumize. Preparing: 42%',
      ),
      (
        'provider, no progress',
        const PreparingDetail(provider: 'TorBox'),
        'Sent to TorBox. Waiting for it to prepare the files.',
      ),
      (
        'provider, stage fetching, no progress',
        const PreparingDetail(
          provider: 'TorBox',
          stage: PreparingStage.fetching,
        ),
        'Sent to TorBox. Waiting for it to prepare the files.',
      ),
      (
        'provider, stage queued',
        const PreparingDetail(provider: 'TorBox', stage: PreparingStage.queued),
        'Sent to TorBox. Waiting in its queue.',
      ),
      (
        'provider, stage finalising',
        const PreparingDetail(
          provider: 'Premiumize',
          progress: 0.9,
          stage: PreparingStage.finalising,
        ),
        // A known progress wins over the stage.
        'Sent to Premiumize. Preparing: 90%',
      ),
      (
        'provider, finalising, no progress',
        const PreparingDetail(
          provider: 'Premiumize',
          stage: PreparingStage.finalising,
        ),
        'Sent to Premiumize. Almost ready.',
      ),
      (
        // The tablet's TorBox transfer of 2026-12-27 (task 7.9).
        'provider, stopped part way',
        _stopped,
        _stoppedLine,
      ),
      (
        'no provider, stopped part way',
        const PreparingDetail(progress: 0.5, stage: PreparingStage.queued),
        'LibriVox is preparing this download. Stopped at 50%: nobody is '
            'sharing the rest of the files right now.',
      ),
      ('no provider', null, 'LibriVox is preparing this download.'),
      (
        'no provider, progress',
        const PreparingDetail(progress: 0.5),
        'LibriVox is preparing this download: 50%',
      ),
      (
        // Task 7.7, the tablet's Premiumize transfer of 2026-12-26: 99.8% from peers, then the second step, whose answers
        // carry no figure; the plugin (0.2.6) reports the stage finalising for them, so the row says "Almost ready"
        // and not "Waiting for it to prepare the files".
        'the end of the fetch: 99.8% from peers',
        const PreparingDetail(
          provider: 'Premiumize',
          progress: 0.998,
          stage: PreparingStage.fetching,
        ),
        'Sent to Premiumize. Preparing: 99%',
      ),
      (
        'the second step after the fetch, as the plugin 0.2.6 reports it',
        const PreparingDetail(
          provider: 'Premiumize',
          stage: PreparingStage.finalising,
        ),
        'Sent to Premiumize. Almost ready.',
      ),
      (
        'never 100% while preparing',
        const PreparingDetail(provider: 'Premiumize', progress: 0.999),
        'Sent to Premiumize. Preparing: 99%',
      ),
    ];
    for (final (name, detail, sentence) in cases) {
      testWidgets(name, (tester) async {
        final s = downloadsScenario;
        final item = _item(s, detail: detail);
        await _open(tester, [item]);
        expect(find.text('Preparing download'), findsOneWidget);
        expect(find.text(sentence), findsOneWidget);
        expect(find.text('Waiting less than a minute'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        // The bar is determinate exactly when a progress is known.
        final percent = detail?.percent;
        expect(
          _bar(tester, item).value,
          percent == null ? isNull : closeTo(percent / 100, 0.0001),
        );
        // It is in the Active section.
        expect(find.text('Active'), findsOneWidget);
      });
    }

    testWidgets('the provider label is plain text, never markup', (
      tester,
    ) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(s, detail: const PreparingDetail(provider: '<b>Premiumize</b>')),
      ]);
      // One plain Text with the label inside the fixed sentence: no spans,
      // no link, no markup rendering.
      final text = find.text(
        'Sent to <b>Premiumize</b>. Waiting for it to prepare the files.',
      );
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).textSpan, isNull);
    });

    testWidgets('offline: the offline sentence, the bar stays', (tester) async {
      final s = downloadsScenario;
      final item = _item(
        s,
        detail: const PreparingDetail(provider: 'Premiumize', progress: 0.42),
      );
      await _open(tester, [item], offline: true);
      expect(
        find.text('Offline. Golpo will check again when you are back online.'),
        findsOneWidget,
      );
      expect(find.textContaining('Sent to Premiumize'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('the time waited', (tester) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(s, title: 'Short', waited: const Duration(seconds: 59)),
        _item(
          s,
          title: 'Twelve',
          waited: const Duration(minutes: 12, seconds: 40),
        ),
      ]);
      expect(find.text('Waiting less than a minute'), findsOneWidget);
      expect(find.text('Waiting 12 min'), findsOneWidget);
    });

    testWidgets('the time waited keeps counting while offline, with no poll', (
      tester,
    ) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(s, title: 'Offline', waited: const Duration(seconds: 50)),
      ], offline: true);
      expect(find.text('Waiting less than a minute'), findsOneWidget);
      // Nothing about the entry changes: only the clock moves.
      s.clock.advance(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Waiting 3 min'), findsOneWidget);
      expect(find.text('Waiting less than a minute'), findsNothing);
    });
  });

  group('a standstill (task 7.9)', () {
    testWidgets('after 5 minutes the row points to the settings, by itself', (
      tester,
    ) async {
      final s = downloadsScenario;
      final item = _item(
        s,
        detail: _stopped,
        unchangedFor: const Duration(minutes: 4, seconds: 50),
      );
      await _open(tester, [item]);
      expect(find.text(_stoppedLine), findsOneWidget);
      expect(find.text(_standstill), findsNothing);
      expect(find.text('Plugin settings'), findsNothing);
      // Only the clock moves.
      s.clock.advance(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(_stoppedLine), findsOneWidget);
      expect(find.text(_standstill), findsOneWidget);
      expect(find.text('Plugin settings'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(s.controller.calls, isEmpty, reason: 'nothing happens by itself');
    });

    testWidgets('an entry of an older app (no figureSince) shows its line '
        'and no settings', (tester) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(
          s,
          detail: _stopped,
          waited: const Duration(minutes: 20),
          unchangedFor: null,
        ),
      ]);
      expect(tester.takeException(), isNull);
      expect(find.text(_stoppedLine), findsOneWidget);
      expect(find.text(_standstill), findsNothing);
      expect(find.text('Plugin settings'), findsNothing);
    });

    testWidgets('a figure that stands still while fetching gets it too', (
      tester,
    ) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(
          s,
          detail: const PreparingDetail(
            provider: 'Premiumize',
            progress: 0.42,
            stage: PreparingStage.fetching,
          ),
          unchangedFor: const Duration(minutes: 5),
        ),
      ]);
      expect(find.text('Sent to Premiumize. Preparing: 42%'), findsOneWidget);
      expect(find.text(_standstill), findsOneWidget);
    });

    testWidgets('not without a provider or without a figure', (tester) async {
      final s = downloadsScenario;
      const long = Duration(minutes: 20);
      await _open(tester, [
        _item(
          s,
          detail: const PreparingDetail(progress: 0.5),
          unchangedFor: long,
        ),
        _item(
          s,
          detail: const PreparingDetail(
            provider: 'TorBox',
            stage: PreparingStage.queued,
          ),
          unchangedFor: long,
        ),
      ]);
      expect(find.text(_standstill), findsNothing);
      expect(find.text('Plugin settings'), findsNothing);
    });

    testWidgets('not while offline', (tester) async {
      final s = downloadsScenario;
      await _open(tester, [
        _item(s, detail: _stopped, unchangedFor: const Duration(minutes: 20)),
      ], offline: true);
      expect(find.text(_standstill), findsNothing);
      expect(find.text('Plugin settings'), findsNothing);
    });

    testWidgets('a screen reader hears it, and both buttons', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final s = downloadsScenario;
        final item = _item(
          s,
          detail: _stopped,
          waited: const Duration(minutes: 12),
          unchangedFor: const Duration(minutes: 6),
        );
        await _open(tester, [item]);
        expect(
          spokenWithValue(rowInfoNode(tester, 'Dracula')),
          'Dracula, preparing download, '
          '$_stoppedLine Waiting 12 min. $_standstill',
        );
        expect(controlNodesOf(tester, item.id).map((n) => n.label), [
          'Cancel Dracula',
          'Plugin settings Dracula',
        ]);
      } finally {
        handle.dispose();
      }
    });
  });

  group('Cancel', () {
    testWidgets('removes the entry at once, with no dialog', (tester) async {
      final s = downloadsScenario;
      final item = _item(s);
      await _open(tester, [item]);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(AlertDialog), findsNothing);
      expect(s.controller.calls, contains('cancel:${item.id}'));
      expect(find.text('Dracula'), findsNothing);
    });
  });

  group('the 30 minutes', () {
    testWidgets('"This is taking longer than usual" and its three fixes', (
      tester,
    ) async {
      final s = downloadsScenario;
      final item = _item(
        s,
        state: DownloadEntryState.needsAttention,
        reason: prepareTooLongReason,
        fix: PluginSettingsAttentionFix.retryAndSettings,
        waited: const Duration(minutes: 31),
      );
      await _open(tester, [item]);
      expect(find.text('Needs attention'), findsWidgets);
      expect(find.text('This is taking longer than usual'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Plugin settings'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(s.controller.calls, contains('retry:${item.id}'));
    });
  });

  group('the announcement', () {
    test('once when it appears, not at each poll, then for what changed', () {
      final s = DownloadsScenario();
      final policy = DownloadAnnouncementPolicy();
      expect(
        policy.update(const []),
        isEmpty,
        reason: 'the first read is silent',
      );
      final first = _item(
        s,
        detail: const PreparingDetail(provider: 'Premiumize', progress: 0.1),
      );
      expect(policy.update([first]), ['Dracula, preparing download']);
      // Three polls with new progress: nothing more is said.
      for (final p in [0.2, 0.5, 0.9]) {
        final polled = DownloadItem(
          entry: DownloadEntry(
            id: first.entry.id,
            kind: first.entry.kind,
            bookId: first.entry.bookId,
            pluginId: first.entry.pluginId,
            itemId: first.entry.itemId,
            title: first.entry.title,
            state: DownloadEntryState.preparing,
            queueOrder: first.entry.queueOrder,
            cellularOnce: false,
            metadataJson: PreparingMetadata.encode(
              PreparingDetail(provider: 'Premiumize', progress: p),
            ),
            enqueuedAt: first.entry.enqueuedAt,
            updatedAt: first.entry.updatedAt,
          ),
          bytesDone: 0,
          totalBytes: 0,
          sampledAt: first.sampledAt,
        );
        expect(policy.update([polled]), isEmpty);
      }
      // The stop is news again, said once with the fixed sentence.
      final stopped = DownloadItem(
        entry: DownloadEntry(
          id: first.entry.id,
          kind: first.entry.kind,
          bookId: first.entry.bookId,
          pluginId: first.entry.pluginId,
          itemId: first.entry.itemId,
          title: first.entry.title,
          state: DownloadEntryState.needsAttention,
          stateReason: prepareTooLongReason,
          attentionFix: PluginSettingsAttentionFix.retryAndSettings,
          queueOrder: first.entry.queueOrder,
          cellularOnce: false,
          enqueuedAt: first.entry.enqueuedAt,
          updatedAt: first.entry.updatedAt,
        ),
        bytesDone: 0,
        totalBytes: 0,
        sampledAt: first.sampledAt,
      );
      expect(policy.update([stopped]), [
        'Dracula needs attention. This is taking longer than usual',
      ]);
      expect(policy.update([stopped]), isEmpty);
    });
  });

  group('targets and layout', () {
    final sizes = <(String, Size, double)>[
      ('320 pt wide at 200% text', const Size(320, 4000), 2),
      ('landscape 800 x 360', const Size(800, 360), 1),
      ('landscape 800 x 360 at 200% text', const Size(800, 360), 2),
    ];
    for (final (themeName, dark) in const [('dark', true), ('light', false)]) {
      for (final (name, size, scale) in sizes) {
        testWidgets('$name, $themeName', (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final s = downloadsScenario;
            final preparing = _item(
              s,
              detail: const PreparingDetail(
                provider: 'Premiumize',
                progress: 0.42,
              ),
              waited: const Duration(minutes: 12),
            );
            final stopped = _item(
              s,
              title: 'Emma',
              state: DownloadEntryState.needsAttention,
              reason: prepareTooLongReason,
              fix: PluginSettingsAttentionFix.retryAndSettings,
            );
            final still = _item(
              s,
              title: 'Persuasion',
              detail: _stopped,
              unchangedFor: const Duration(minutes: 6),
            );
            await _open(
              tester,
              [preparing, still, stopped],
              dark: dark,
              scale: scale,
              size: size,
            );
            expect(tester.takeException(), isNull, reason: 'overflow');
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            await expectControlsReachable(tester, preparing.id);
            await expectControlsReachable(tester, still.id);
            await expectControlsReachable(tester, stopped.id);
          } finally {
            handle.dispose();
          }
        });
      }
    }
  });

  group('what a screen reader reads', () {
    testWidgets('one sentence, with the percent, then Cancel', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final s = downloadsScenario;
        final item = _item(
          s,
          detail: const PreparingDetail(provider: 'Premiumize', progress: 0.42),
          waited: const Duration(minutes: 2),
        );
        await _open(tester, [item]);
        final node = rowInfoNode(tester, 'Dracula');
        expect(
          spokenWithValue(node),
          'Dracula, preparing download, '
          'Sent to Premiumize. Preparing: 42% Waiting 2 min.',
        );
        final controls = controlNodesOf(tester, item.id);
        expect(controls.map((n) => n.label), ['Cancel Dracula']);
        expect(
          controls.single.getSemanticsData().flagsCollection.isButton,
          isTrue,
        );
      } finally {
        handle.dispose();
      }
    });
  });
}
