// Fixes for a plugin without the `account` capability, at the first request
// (add-librivox-debrid task 2.3; downloads spec "Fixes for a plugin without
// an account"). Plugins WITH an account keep today's outcomes exactly.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

const _title = PluginTitle(
  pluginId: 'org.golpo.librivox',
  pluginName: 'LibriVox',
  sourceId: 'beacon-second-reader',
);

void main() {
  late FakeDownloadSink sink;
  late StartDescriptorResult answer;
  late FakeDownloadDescriptorPort port;
  late AcquisitionEnqueuer enqueuer;

  setUp(() {
    sink = FakeDownloadSink();
    answer = const StartDescriptorFailed('network');
    port = FakeDownloadDescriptorPort((_) async => answer);
    enqueuer = AcquisitionEnqueuer(descriptors: port, manager: sink);
  });
  tearDown(() => enqueuer.dispose());

  Future<DownloadStartOutcome> start() =>
      enqueuer.start(_title, bookTitle: 'Beacon Second Reader');

  String shown(DownloadStartOutcome o) =>
      AcquisitionDownload(o, pluginName: 'LibriVox').message;

  group('without the account capability', () {
    test(
      'auth-required: "Check this plugin\'s settings", Plugin settings',
      () async {
        answer = const StartDescriptorFailed(
          'auth-required',
          pluginHasAccount: false,
        );
        final o = await start();
        expect(o, isA<DownloadNeedsPluginSettings>());
        expect(shown(o), "Check this plugin's settings");
        expect((o as DownloadNeedsPluginSettings).fixes, [
          PluginSettingsFix.pluginSettings,
        ]);
        expect(sink.requests, isEmpty);
      },
    );

    test('not-entitled: names the plugin; Try again, Plugin settings', () async {
      answer = const StartDescriptorFailed(
        'not-entitled',
        reason: 'plugin supplied words that must never show',
        pluginHasAccount: false,
      );
      final o = await start();
      expect(
        shown(o),
        'LibriVox could not prepare this download. Its activity log says why.',
      );
      expect((o as DownloadNeedsPluginSettings).fixes, [
        PluginSettingsFix.tryAgain,
        PluginSettingsFix.pluginSettings,
      ]);
    });

    test('network: names the plugin, never the store text; Try again, '
        'Plugin settings', () async {
      answer = const StartDescriptorFailed('network', pluginHasAccount: false);
      final o = await start();
      expect(shown(o), 'LibriVox could not be reached. Try again.');
      expect(shown(o), isNot(DownloadStartStrings.willRetry));
      expect((o as DownloadNeedsPluginSettings).fixes, [
        PluginSettingsFix.tryAgain,
        PluginSettingsFix.pluginSettings,
      ]);
    });

    test('Try again asks getDownload again; it never queues a download by '
        'itself', () async {
      answer = const StartDescriptorFailed(
        'not-entitled',
        pluginHasAccount: false,
      );
      await start();
      await start();
      expect(port.calls, 2);
      expect(sink.requests, isEmpty);
    });

    test('other failures keep today\'s outcome', () async {
      answer = const StartDescriptorFailed(
        'plugin-fault',
        pluginHasAccount: false,
      );
      expect(await start(), isA<DownloadWillRetry>());
    });

    test('a later descriptor still queues after a fix', () async {
      answer = const StartDescriptorFailed(
        'auth-required',
        pluginHasAccount: false,
      );
      await start();
      answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000]),
      );
      expect(await start(), isA<DownloadStarted>());
    });
  });

  group('with the account capability (today, unchanged)', () {
    for (final code in ['auth-required', 'not-entitled', 'network']) {
      test(
        '$code stays DownloadWillRetry with its own text and action',
        () async {
          answer = StartDescriptorFailed(code);
          final o = await start();
          expect(o, isA<DownloadWillRetry>());
          expect((o as DownloadWillRetry).code, code);
          final state = AcquisitionDownload(o, pluginName: 'LibriVox');
          expect(state.message, DownloadStartStrings.willRetry);
          expect(state.actionLabel, DownloadStartStrings.downloadNow);
        },
      );
    }
  });

  test('retryAll repeats a no-account network failure only', () async {
    answer = const StartDescriptorFailed('network', pluginHasAccount: false);
    await start();
    final before = port.calls;
    await enqueuer.retryAll({_title: 'Beacon Second Reader'});
    expect(port.calls, before + 1);
  });
}
