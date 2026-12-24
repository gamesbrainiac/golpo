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

/// The download notification types over the platform's local notifications.
/// Tests override [localNotifierProvider] with a `FakeLocalNotifier`.
final downloadNotifierProvider = FutureProvider<DownloadNotifier>(
  (ref) async => LocalDownloadNotifier(
    notifier: ref.watch(localNotifierProvider),
    switches: await ref.watch(downloadNotificationSettingsProvider.future),
    playbackSettings: await ref.watch(playbackSettingsStoreProvider.future),
  ),
);
