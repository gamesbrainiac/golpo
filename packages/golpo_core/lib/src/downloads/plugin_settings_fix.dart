/// Host texts and fixes for a `getDownload` failure of a plugin WITHOUT the
/// `account` capability (add-librivox-debrid task 2.3; downloads spec "Fixes
/// for a plugin without an account").
///
/// Such a plugin cannot sign in, so its failures are mended in its own
/// settings: `auth-required` offers "Plugin settings"; `not-entitled` and
/// `network` offer "Try again" and "Plugin settings". A `network` failure
/// names the plugin ("LibriVox could not be reached. Try again.", task
/// 6.2), never the store text "This book is available. Download will retry.".
/// Plugins WITH the `account` capability keep their own texts and fixes
/// (sign in, retry). All text here is host text, never the plugin's. There
/// is no silent fallback to a direct download and no one-tap direct
/// download: the listener changes the route in Plugin settings and taps
/// Download again.
///
/// One exception (add-librivox-debrid design D15, from REF-733): a
/// first-request `not-entitled` with reason `not-found` (a recording that
/// is not finished or not in the catalogue) is not something a setting can
/// fix, so it reads "This title is not available from {plugin} right now."
/// and offers only Download again. Refresh failures do not use [of] and
/// keep their needs-attention rows.
library;

/// A button of the fix, in the order shown.
enum PluginSettingsFix {
  /// Asks the same step again.
  tryAgain,

  /// Opens the plugin's detail screen.
  pluginSettings,

  /// The Download action, offered again (the `not-found` outcome, D15).
  download,
}

/// The words of the fixes.
abstract final class PluginSettingsFixStrings {
  /// `auth-required`.
  static const checkSettings = "Check this plugin's settings";

  /// `not-entitled`.
  static String couldNotPrepare(String pluginName) =>
      '$pluginName could not prepare this download. Its activity log says '
      'why.';

  /// `network` (add-librivox-debrid task 6.2): a plugin without an account
  /// owns nothing for the listener, so the store text "This book is available.
  /// Download will retry." would be wrong; this names the plugin instead.
  static String unreachable(String pluginName) =>
      '$pluginName could not be reached. Try again.';

  /// `not-entitled` reason `not-found` at the first request (D15): fixed
  /// host text; the plugin's own message is never shown.
  static String notAvailable(String pluginName) =>
      'This title is not available from $pluginName right now.';

  /// Button of [PluginSettingsFix.download].
  static const download = 'Download';

  /// The same text in a needs-attention row.
  static const networkAttention = 'The connection was lost. Try again.';

  /// Button.
  static const tryAgain = 'Try again';

  /// Button; opens the plugin detail screen.
  static const pluginSettings = 'Plugin settings';
}

/// Attention fix identifiers of a needs-attention entry whose plugin has no
/// account. Stored in the entry's `attentionFix`.
abstract final class PluginSettingsAttentionFix {
  /// Only "Plugin settings" (and "Remove").
  static const settingsOnly = 'plugin-settings';

  /// "Try again", "Plugin settings" (and "Remove").
  static const retryAndSettings = 'retry-plugin-settings';
}

/// What a failure of a plugin without an account is shown as.
final class PluginSettingsFailure {
  const PluginSettingsFailure._(this.code, this.fixes, {this.notFound = false});

  /// The taxonomy word: `auth-required`, `not-entitled` or `network`.
  final String code;

  /// True for `not-entitled` with reason `not-found` (D15): "This title is
  /// not available from {plugin} right now." with only Download again.
  final bool notFound;

  /// The buttons, in order.
  final List<PluginSettingsFix> fixes;

  /// The host sentence for [pluginName].
  String message(String pluginName) => switch (code) {
    _ when notFound => PluginSettingsFixStrings.notAvailable(pluginName),
    'auth-required' => PluginSettingsFixStrings.checkSettings,
    'not-entitled' => PluginSettingsFixStrings.couldNotPrepare(pluginName),
    _ => PluginSettingsFixStrings.unreachable(pluginName),
  };

  static const _authRequired = PluginSettingsFailure._('auth-required', [
    PluginSettingsFix.pluginSettings,
  ]);
  static const _notEntitled = PluginSettingsFailure._('not-entitled', [
    PluginSettingsFix.tryAgain,
    PluginSettingsFix.pluginSettings,
  ]);
  static const _notFound = PluginSettingsFailure._('not-entitled', [
    PluginSettingsFix.download,
  ], notFound: true);
  static const _network = PluginSettingsFailure._('network', [
    PluginSettingsFix.tryAgain,
    PluginSettingsFix.pluginSettings,
  ]);

  /// The mapping of a first-request `getDownload` failure [code] (with the
  /// plugin's [reason], when it gave one) of a plugin that is
  /// [pluginHasAccount] or not; null when today's handling applies (every
  /// plugin with an account, and every other code).
  static PluginSettingsFailure? of(
    String code, {
    required bool pluginHasAccount,
    String? reason,
  }) {
    if (pluginHasAccount) return null;
    return switch (code) {
      'auth-required' => _authRequired,
      'not-entitled' when reason == 'not-found' => _notFound,
      'not-entitled' => _notEntitled,
      'network' => _network,
      _ => null,
    };
  }
}
