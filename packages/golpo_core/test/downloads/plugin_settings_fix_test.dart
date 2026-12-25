// The `not-found` outcome of a plugin without an account (add-librivox-debrid
// design D15, from REF-733): a first-request `not-entitled` with reason
// `not-found` is a fixed host sentence with only Download again; plugins
// with an account, and `not-entitled` without that reason, keep today's.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  group('not-entitled reason not-found, plugin without an account', () {
    final f = PluginSettingsFailure.of(
      'not-entitled',
      pluginHasAccount: false,
      reason: 'not-found',
    )!;

    test('fixed host sentence naming the plugin', () {
      expect(
        f.message('LibriVox'),
        'This title is not available from LibriVox right now.',
      );
      expect(f.notFound, isTrue);
      expect(f.code, 'not-entitled');
    });

    test('neither Try again nor Plugin settings: only Download again', () {
      expect(f.fixes, [PluginSettingsFix.download]);
      expect(PluginSettingsFixStrings.download, 'Download');
    });
  });

  test('not-entitled with another or no reason keeps its fixes', () {
    for (final reason in [null, 'other']) {
      final f = PluginSettingsFailure.of(
        'not-entitled',
        pluginHasAccount: false,
        reason: reason,
      )!;
      expect(f.notFound, isFalse);
      expect(
        f.message('LibriVox'),
        'LibriVox could not prepare this download. Its activity log says why.',
      );
      expect(f.fixes, [
        PluginSettingsFix.tryAgain,
        PluginSettingsFix.pluginSettings,
      ]);
    }
  });

  test('other codes ignore the reason', () {
    final f = PluginSettingsFailure.of(
      'network',
      pluginHasAccount: false,
      reason: 'not-found',
    )!;
    expect(f.notFound, isFalse);
    expect(f.message('LibriVox'), 'LibriVox could not be reached. Try again.');
  });

  test('a plugin with an account keeps today\'s handling', () {
    expect(
      PluginSettingsFailure.of(
        'not-entitled',
        pluginHasAccount: true,
        reason: 'not-found',
      ),
      isNull,
    );
  });

  group('through the download step (first request)', () {
    const title = PluginTitle(
      pluginId: 'org.golpo.librivox',
      pluginName: 'LibriVox',
      sourceId: 'beacon-second-reader',
    );
    late FakeDownloadSink sink;
    late StartDescriptorResult answer;
    late FakeDownloadDescriptorPort port;
    late AcquisitionEnqueuer enqueuer;

    setUp(() {
      sink = FakeDownloadSink();
      answer = const StartDescriptorFailed(
        'not-entitled',
        reason: 'not-found',
        pluginHasAccount: false,
      );
      port = FakeDownloadDescriptorPort((_) async => answer);
      enqueuer = AcquisitionEnqueuer(descriptors: port, manager: sink);
    });
    tearDown(() => enqueuer.dispose());

    Future<DownloadStartOutcome> start() =>
        enqueuer.start(title, bookTitle: 'Beacon Second Reader');

    test('no account: the fixed sentence, Download again, nothing queued, '
        'and Download asks getDownload again', () async {
      final o = await start();
      expect(o, isA<DownloadNeedsPluginSettings>());
      final state = AcquisitionDownload(o, pluginName: 'LibriVox');
      expect(
        state.message,
        'This title is not available from LibriVox right now.',
      );
      expect((o as DownloadNeedsPluginSettings).fixes, [
        PluginSettingsFix.download,
      ]);
      expect(sink.requests, isEmpty);
      await start();
      expect(port.calls, 2);
    });

    test('with an account: today\'s outcome', () async {
      answer = const StartDescriptorFailed('not-entitled', reason: 'not-found');
      final o = await start();
      expect(o, isNot(isA<DownloadNeedsPluginSettings>()));
      expect(
        AcquisitionDownload(o, pluginName: 'LibriVox').message,
        isNot(contains('not available')),
      );
    });
  });
}
