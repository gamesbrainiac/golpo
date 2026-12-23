// The needs-attention fix table of a plugin without the `account`
// capability (add-librivox-debrid task 2.3; downloads spec "Fixes for a
// plugin without an account", scenario "Refresh with a key that was
// revoked"). Plugins WITH an account keep Sign in and today's texts.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

void main() {
  late DownloadManagerRig rig;

  setUp(() => rig = DownloadManagerRig());
  tearDown(() => rig.close());

  Future<DownloadEntry> refreshFails(
    DescriptorFetchError error, {
    required bool pluginHasAccount,
    bool network = false,
  }) async {
    await rig.enqueue(
      'A',
      descriptor: DownloadManagerRig.descriptor(slug: 'A'),
    );
    rig.engine.emit(
      TransferProgress(rig.transferOf('A', 0), bytesDone: 400, etag: '"v1"'),
    );
    await rig.settle();
    rig.refreshSource.failWith(
      error,
      pluginHasAccount: pluginHasAccount,
      pluginNetworkError: network,
    );
    rig.engine.fail(rig.transferOf('A', 0), TransferFailureKind.linkRejected);
    await pumpEventQueue();
    // Each retry waits; the last answer ends in needs-attention.
    for (var i = 1; i < DownloadLimits.maxDescriptorRefreshes; i++) {
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await pumpEventQueue();
    }
    await rig.settle();
    return (await rig.store.find(rig.idOf('A')))!.entry;
  }

  group('without the account capability', () {
    test(
      'auth-required: Check this plugin\'s settings, Plugin settings only',
      () async {
        final e = await refreshFails(
          DescriptorFetchError.authRequired,
          pluginHasAccount: false,
        );
        expect(e.state, DownloadEntryState.needsAttention);
        expect(e.stateReason, RefreshAttention.settingsAuth.code);
        expect(e.attentionFix, PluginSettingsAttentionFix.settingsOnly);
        expect(
          RefreshAttention.settingsAuth.userMessage,
          "Check this plugin's settings",
        );
      },
    );

    test('not-entitled: Try again and Plugin settings', () async {
      final e = await refreshFails(
        DescriptorFetchError.notEntitled,
        pluginHasAccount: false,
      );
      expect(e.stateReason, RefreshAttention.settingsNotEntitled.code);
      expect(e.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
    });

    test('network that keeps failing: Try again and Plugin settings', () async {
      final e = await refreshFails(
        DescriptorFetchError.transient,
        pluginHasAccount: false,
        network: true,
      );
      expect(e.stateReason, RefreshAttention.settingsNetwork.code);
      expect(e.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
    });

    test('another transient failure is today\'s refresh-failed', () async {
      final e = await refreshFails(
        DescriptorFetchError.transient,
        pluginHasAccount: false,
      );
      expect(e.stateReason, RefreshAttention.failed.code);
      expect(e.attentionFix, DownloadManager.retryFix);
    });
  });

  group('with the account capability (today, unchanged)', () {
    test('auth-required: Sign in', () async {
      final e = await refreshFails(
        DescriptorFetchError.authRequired,
        pluginHasAccount: true,
      );
      expect(e.stateReason, 'auth-required');
      expect(e.attentionFix, DownloadManager.signInFix);
      expect(
        RefreshAttention.signIn.userMessage,
        'Sign in to continue this download',
      );
    });

    test('not-entitled: not-entitled with retry', () async {
      final e = await refreshFails(
        DescriptorFetchError.notEntitled,
        pluginHasAccount: true,
      );
      expect(e.stateReason, 'not-entitled');
      expect(e.attentionFix, DownloadManager.retryFix);
    });

    test('network that keeps failing: refresh-failed with retry', () async {
      final e = await refreshFails(
        DescriptorFetchError.transient,
        pluginHasAccount: true,
        network: true,
      );
      expect(e.stateReason, 'refresh-failed');
      expect(e.attentionFix, DownloadManager.retryFix);
    });
  });
}
