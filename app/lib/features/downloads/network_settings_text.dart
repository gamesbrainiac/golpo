// Every word of the download network settings (add-search-and-downloads task
// 3.33; spec downloads, "Network policy"): the Settings section, the
// per-plugin override and the one-off cellular announcement.

import 'package:golpo_core/golpo_core.dart';

/// The Settings section heading.
const downloadsSettingsHeading = 'Downloads';

/// The switch's visible title and spoken label (its state is added by the
/// platform).
const wifiOnlyTitle = 'Download over Wi-Fi only';

/// What the switch does.
const wifiOnlyExplanation =
    'When on, downloads wait for Wi-Fi so they do not use mobile data. '
    'Plugins can override this.';

/// The heading of a plugin's override and what it is.
const networkOverrideHeading = 'Download network';
const networkOverrideExplanation =
    'Choose which networks this plugin may download on.';

/// The visible text of each override choice (spec wording).
String networkModeText(NetworkMode mode) => switch (mode) {
  NetworkMode.inherit => 'Use global setting',
  NetworkMode.wifiOnly => 'Wi-Fi only',
  NetworkMode.anyNetwork => 'Any network',
};

/// The spoken label of one choice: what it changes and its value.
String networkModeLabel(String pluginName, NetworkMode mode) =>
    'Downloads from $pluginName: ${networkModeText(mode)}';
