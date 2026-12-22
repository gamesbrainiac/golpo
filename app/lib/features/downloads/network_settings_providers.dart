import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// "Download over Wi-Fi only" and the per-plugin overrides, read from and
/// written to the library settings store (keys `downloads.wifiOnly` and
/// `downloads.network.<pluginId>`; neither is included in backups).
///
/// The download manager reads the same keys. When the manager is wired it
/// holds its own [DownloadNetworkSettings]: the wiring task must override
/// this provider with that instance so a change here re-runs its scheduler
/// at once (a second instance only reaches the manager on its next load).
final downloadNetworkSettingsProvider = FutureProvider<DownloadNetworkSettings>(
  (ref) async => DownloadNetworkSettings.load(
    DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
  ),
);
