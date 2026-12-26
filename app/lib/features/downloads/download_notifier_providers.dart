import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The three download notification switches, stored in the library settings
/// store (keys `downloads.notify.*`; included in backups, see
/// [DownloadNotificationType.settingKey]).
final downloadNotificationSettingsProvider =
    FutureProvider<DownloadNotificationSettings>(
      (ref) async => DownloadNotificationSettings(
        DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
      ),
    );

/// Counts the changes of the three download switches (Settings), so a
/// progress surface that is already showing looks at its switch again at
/// once (task 3.32: turning "Download progress" off ends a running Live
/// Activity).
final downloadNotificationSwitchEpochProvider =
    NotifierProvider<DownloadNotificationSwitchEpoch, int>(
      DownloadNotificationSwitchEpoch.new,
    );

/// The counter behind [downloadNotificationSwitchEpochProvider].
class DownloadNotificationSwitchEpoch extends Notifier<int> {
  @override
  int build() => 0;

  /// A switch was stored.
  void changed() => state++;
}

/// The download notification types over the platform's local notifications.
/// Tests override [localNotifierProvider] with a `FakeLocalNotifier`.
final downloadNotifierProvider = FutureProvider<DownloadNotifier>(
  (ref) async => LocalDownloadNotifier(
    notifier: ref.watch(localNotifierProvider),
    switches: await ref.watch(downloadNotificationSettingsProvider.future),
    playbackSettings: await ref.watch(playbackSettingsStoreProvider.future),
  ),
);
