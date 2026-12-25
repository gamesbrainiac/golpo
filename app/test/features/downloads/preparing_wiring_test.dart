// A preparing download through the app's real download pipeline (task 7.4 of
// add-librivox-debrid; design D15): the app's own providers over a real
// library database file, the real manager and the real enqueuer. The same
// entry that preparing shows becomes the download and the book; after a
// restart the entry is asked again at once and, past the 30 minutes, needs
// attention until "Try again". No wall-clock waits: the core's clock fires
// its timers at once.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_wiring_rig.dart';

const _preparing = StartDescriptorFailed(
  'rate-limited',
  retryAfterSeconds: 30,
  pluginHasAccount: false,
  preparing: PreparingDetail(provider: 'Premiumize', progress: 0.42),
);

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  test('the preparing entry becomes the download and the book', () async {
    await rig.launch();
    final descriptor = rig.offer(
      'beacon',
      'beacon.mp3',
      wiringAudio,
      sha256: await rig.sha256Of(wiringAudio),
    );
    var answers = 0;
    rig.plugins.startScripts['beacon'] = () async =>
        ++answers <= 3 ? _preparing : StartDescriptorFetched(descriptor);

    final started = rig.acquire('beacon', 'Beacon Second Reader');
    final preparing = await rig.entryIn(
      'Beacon Second Reader',
      DownloadEntryState.preparing,
    );
    expect(preparing.preparingDetail?.provider, 'Premiumize');
    expect(preparing.preparingDetail?.percent, 42);
    expect(preparing.sourceName, 'Mock Store');

    expect(await started, isA<DownloadStarted>());
    final finished = await rig.entryIn(
      'Beacon Second Reader',
      DownloadEntryState.finished,
    );
    // The same entry, and only one of it.
    expect(finished.id, preparing.id);
    expect(finished.entry.bookId, preparing.entry.bookId);
    final all = await rig.controller.items.first;
    expect(
      all.where((i) => i.entry.title == 'Beacon Second Reader'),
      hasLength(1),
    );
    expect(await rig.libraryBooks(), hasLength(1));
  });

  test(
    'a restart asks again at once; the cap stops it; Try again goes on',
    () async {
      await rig.launch();
      var calls = 0;
      var firstProcess = true;
      final hang = Completer<StartDescriptorResult>();
      rig.plugins.startScripts['beacon'] = () {
        calls++;
        // The first call creates the entry; a later call of the process that
        // is about to die never answers; every call of the next one says
        // "still preparing".
        return calls > 1 && firstProcess
            ? hang.future
            : Future.value(_preparing);
      };

      unawaited(rig.acquire('beacon', 'Beacon Second Reader'));
      final before = await rig.entryIn(
        'Beacon Second Reader',
        DownloadEntryState.preparing,
      );

      firstProcess = false;
      await rig.relaunch();
      // The entry is still there, and the new process asked at once, without a
      // tap: until the 30 minutes (on the clock that fires at once) are over.
      final stopped = await rig.entryIn(
        'Beacon Second Reader',
        DownloadEntryState.needsAttention,
      );
      expect(stopped.id, before.id);
      expect(stopped.entry.stateReason, prepareTooLongReason);
      expect(
        DownloadsText.attention(stopped),
        'This is taking longer than usual',
      );
      expect(
        stopped.entry.attentionFix,
        PluginSettingsAttentionFix.retryAndSettings,
      );
      expect(calls, greaterThan(3), reason: 'it kept asking, then stopped');
      final callsAtStop = calls;

      // "Try again": the same entry, asked at once, a fresh cap.
      await rig.controller.retry(stopped.id);
      while (calls == callsAtStop) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final again = await rig.entryIn(
        'Beacon Second Reader',
        DownloadEntryState.needsAttention,
      );
      expect(again.id, before.id);
      expect(calls, greaterThan(callsAtStop + 3));
    },
  );

  test('Cancel in the tab removes the entry', () async {
    await rig.launch();
    final gate = Completer<StartDescriptorResult>();
    var calls = 0;
    rig.plugins.startScripts['beacon'] = () {
      calls++;
      return calls == 1 ? Future.value(_preparing) : gate.future;
    };
    unawaited(rig.acquire('beacon', 'Beacon Second Reader'));
    final item = await rig.entryIn(
      'Beacon Second Reader',
      DownloadEntryState.preparing,
    );
    await rig.controller.cancel(item.id);
    final items = await rig.itemsWhere((i) => i.isEmpty);
    expect(items, isEmpty);
    gate.complete(_preparing);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(calls, lessThanOrEqualTo(2), reason: 'no poll after the cancel');
  });
}
