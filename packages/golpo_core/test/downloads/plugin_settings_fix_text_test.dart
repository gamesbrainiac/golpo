// The host texts of a `getDownload` failure of a plugin without an account
// (add-librivox-debrid task 6.2; downloads spec "Fixes for a plugin without
// an account"): a network failure names the plugin and never says "This book
// is available", which is store wording for a plugin with an account.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  group('a plugin without an account', () {
    test('network: "<plugin> could not be reached. Try again." with Try '
        'again and Plugin settings', () {
      final f = PluginSettingsFailure.of('network', pluginHasAccount: false)!;
      expect(
        f.message('LibriVox'),
        'LibriVox could not be reached. Try again.',
      );
      expect(f.message('LibriVox'), isNot(contains('This book is available')));
      expect(f.fixes, [
        PluginSettingsFix.tryAgain,
        PluginSettingsFix.pluginSettings,
      ]);
    });

    test('not-entitled keeps the activity log sentence', () {
      final f = PluginSettingsFailure.of(
        'not-entitled',
        pluginHasAccount: false,
      )!;
      expect(
        f.message('LibriVox'),
        'LibriVox could not prepare this download. Its activity log says why.',
      );
    });

    test('auth-required keeps its text', () {
      final f = PluginSettingsFailure.of(
        'auth-required',
        pluginHasAccount: false,
      )!;
      expect(f.message('LibriVox'), "Check this plugin's settings");
    });
  });

  test('a plugin with an account keeps today\'s handling and text', () {
    for (final code in ['auth-required', 'not-entitled', 'network']) {
      expect(PluginSettingsFailure.of(code, pluginHasAccount: true), isNull);
    }
    expect(
      DownloadStartStrings.willRetry,
      'This book is available. Download will retry.',
    );
  });
}
