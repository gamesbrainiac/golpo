import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/settings/notifications_controller.dart';
import 'package:golpo/platform/system_settings/system_settings_opener.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the "Notifications are off" hint.
const notificationsOffHintKey = ValueKey('downloads-notifications-off');

/// Key of the hint's link to the system settings.
const notificationsOffLinkKey = ValueKey('downloads-notifications-settings');

/// Opens the app's page in the system settings; tests override it.
final systemSettingsOpenerProvider = Provider<SystemSettingsOpener>(
  (ref) => PlatformSystemSettingsOpener(
    openAndroid: ref.watch(nearbyDevicesPermissionPortProvider).openSettings,
  ),
);

/// One line at the top of the Downloads tab when the system blocks
/// notifications for Golpo, with a link to the system settings. Downloads run
/// either way; nothing here asks for the permission.
class NotificationsOffHint extends ConsumerWidget {
  const NotificationsOffHint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final off = ref.watch(notificationsSettingsProvider).value?.blockedBySystem;
    if (off != true) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      key: notificationsOffHintKey,
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            DownloadsText.notificationsOff,
            style: theme.textTheme.bodyMedium,
          ),
          TextButton(
            key: notificationsOffLinkKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(downloadTarget, downloadTarget),
            ),
            onPressed: () => unawaited(
              ref.read(systemSettingsOpenerProvider).openAppSettings(),
            ),
            child: const Text(DownloadsText.notificationsOffLink),
          ),
        ],
      ),
    );
  }
}
