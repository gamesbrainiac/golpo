import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/downloads/network_settings_text.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the "Download over Wi-Fi only" row, for tests.
const wifiOnlySwitchKey = ValueKey('downloads-wifi-only-switch');

/// Smallest target: 44 pt (the iOS minimum; Android's 48 dp is met by the row).
const double _minTarget = 48;

/// The Settings section for downloads: "Download over Wi-Fi only", on until
/// the user turns it off. The choice is the one the download manager reads.
class DownloadsSettingsSection extends ConsumerStatefulWidget {
  const DownloadsSettingsSection({super.key});

  @override
  ConsumerState<DownloadsSettingsSection> createState() =>
      _DownloadsSettingsSectionState();
}

class _DownloadsSettingsSectionState
    extends ConsumerState<DownloadsSettingsSection> {
  Future<void> _set(bool on) async {
    final settings = ref.read(downloadNetworkSettingsProvider).value;
    if (settings == null) return;
    await settings.setWifiOnly(on);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(downloadNetworkSettingsProvider).value;
    // On by default, also before the stored value is read.
    final on = settings?.wifiOnly ?? true;
    final toggle = settings == null ? null : () => unawaited(_set(!on));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              downloadsSettingsHeading,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        Semantics(
          key: wifiOnlySwitchKey,
          container: true,
          toggled: on,
          enabled: toggle != null,
          label: wifiOnlyTitle,
          hint: wifiOnlyExplanation,
          excludeSemantics: true,
          onTap: toggle,
          child: InkWell(
            onTap: toggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(wifiOnlyTitle),
                        Text(
                          wifiOnlyExplanation,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Switch(
                      value: on,
                      onChanged: toggle == null ? null : (_) => toggle(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
