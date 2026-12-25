// The validated preparing detail (host API 1.2; add-librivox-debrid task
// 7.2, design D15) in the download step: the value type, and its carriage
// from a `getDownload` failure (`StartDescriptorFailed.preparing`) to the
// preparing status (`DownloadPreparing.preparing`) at each poll. Every wait
// runs on a FakeClock.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

const _title = PluginTitle(
  pluginId: 'org.golpo.librivox',
  pluginName: 'LibriVox',
  sourceId: 'beacon-second-reader',
);

void main() {
  group('PreparingDetail', () {
    test('percent is rounded down and never 100 while preparing', () {
      expect(const PreparingDetail(progress: 0.42).percent, 42);
      expect(const PreparingDetail(progress: 0.999).percent, 99);
      expect(const PreparingDetail(progress: 1).percent, 99);
      expect(const PreparingDetail(progress: 0).percent, 0);
      expect(const PreparingDetail(provider: 'TorBox').percent, isNull);
    });

    test('equality, emptiness and a toString without the provider', () {
      const a = PreparingDetail(
        provider: 'TorBox',
        progress: 0.5,
        stage: PreparingStage.fetching,
      );
      expect(
        a,
        const PreparingDetail(
          provider: 'TorBox',
          progress: 0.5,
          stage: PreparingStage.fetching,
        ),
      );
      expect(a.hashCode, isNot(const PreparingDetail().hashCode));
      expect(a, isNot(const PreparingDetail(provider: 'TorBox')));
      expect(const PreparingDetail().isEmpty, isTrue);
      expect(a.isEmpty, isFalse);
      expect(a.toString(), isNot(contains('TorBox')));
    });

    test('stages are a closed set of three words', () {
      expect(PreparingStage.values.map((s) => s.wireName), [
        'queued',
        'fetching',
        'finalising',
      ]);
      expect(PreparingStage.fromWireName('fetching'), PreparingStage.fetching);
      expect(PreparingStage.fromWireName('seeding'), isNull);
      expect(PreparingStage.fromWireName(1), isNull);
    });

    test('a failure carries none by default', () {
      expect(const StartDescriptorFailed('rate-limited').preparing, isNull);
    });
  });

  group('carried to the preparing status at each poll', () {
    late FakeClock clock;
    late List<StartDescriptorResult> script;
    late AcquisitionEnqueuer enqueuer;

    setUp(() {
      clock = FakeClock();
      script = [];
      enqueuer = AcquisitionEnqueuer(
        descriptors: FakeDownloadDescriptorPort(
          (_) async => script.length > 1 ? script.removeAt(0) : script.single,
        ),
        manager: FakeDownloadSink(),
        clock: clock,
      );
    });
    tearDown(() => enqueuer.dispose());

    test('the last answer\'s detail, replaced at each poll, and none when '
        'an answer has none', () async {
      const first = PreparingDetail(
        provider: 'Premiumize',
        progress: 0.42,
        stage: PreparingStage.fetching,
      );
      const second = PreparingDetail(provider: 'Premiumize', progress: 0.6);
      script = [
        const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
          preparing: first,
        ),
        const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
          preparing: second,
        ),
        const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
        ),
        StartDescriptorFetched(DownloadManagerRig.descriptor(sizes: [1000])),
      ];
      DownloadStartOutcome? out;
      unawaited(
        enqueuer
            .start(_title, bookTitle: 'Beacon Second Reader')
            .then((o) => out = o),
      );
      await pumpEventQueue();
      expect(
        (enqueuer.statusOf(_title)! as DownloadPreparing).preparing,
        first,
      );
      clock.advance(const Duration(seconds: 30));
      await pumpEventQueue();
      expect(
        (enqueuer.statusOf(_title)! as DownloadPreparing).preparing,
        second,
      );
      clock.advance(const Duration(seconds: 30));
      await pumpEventQueue();
      expect(
        (enqueuer.statusOf(_title)! as DownloadPreparing).preparing,
        isNull,
      );
      clock.advance(const Duration(seconds: 30));
      await pumpEventQueue();
      expect(out, isA<DownloadStarted>());
    });
  });
}
