import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The log side of the plugin host, as the log screen sees it (task 6.9 of
/// add-plugin-runtime; plugin-sandbox spec, "Per-plugin structured logs").
///
/// A separate port (as [PluginSettingsPort] is) so the screens that do not
/// show logs need no change. The entries are the host store's: already
/// secret-redacted on every read (`PluginLogStore` redacts on add, on write
/// and on read), so nothing here redacts again or may bypass the store. The
/// production adapter is `HostPluginPort` over `PluginHost.logs`.
abstract interface class PluginLogPort {
  /// The stored entries of [pluginId], newest first (at most the store's
  /// per-plugin bound), emitted now and after every change.
  Stream<List<StoredPluginLog>> watchLog(String pluginId);

  /// Every stored entry of [pluginId], oldest first, for the user's export.
  Future<List<StoredPluginLog>> exportLog(String pluginId);

  /// The entry [entryId] of [pluginId] as it may be shown now, or null when
  /// it is no longer in the log. For a copy: a secret learned since the entry
  /// was listed is hidden.
  Future<StoredPluginLog?> readLogEntry(String pluginId, int entryId);

  /// Deletes every message and request entry of [pluginId], nothing else.
  Future<void> clearLog(String pluginId);

  /// When the detailed log of [pluginId] ends, or null while it is off: now
  /// and after every change, its end by itself included.
  Stream<DateTime?> watchDetailedLog(String pluginId);

  /// Turns the detailed log of [pluginId] on for its fixed time, or off.
  Future<void> setDetailedLog(String pluginId, {required bool on});
}

/// The log port: `DeferredPluginLogPort` over `pluginHostProvider`. Tests
/// override it with a fake.
final pluginLogPortProvider = Provider<PluginLogPort>(
  (ref) => DeferredPluginLogPort(ref.watch(pluginHostProvider.future)),
);

/// The live entries of one plugin's log, newest first.
final pluginLogEntriesProvider = StreamProvider.autoDispose
    .family<List<StoredPluginLog>, String>(
      (ref, pluginId) => ref.watch(pluginLogPortProvider).watchLog(pluginId),
    );

/// When the detailed log of one plugin ends, or null while it is off.
final pluginDetailedLogProvider = StreamProvider.autoDispose
    .family<DateTime?, String>(
      (ref, pluginId) =>
          ref.watch(pluginLogPortProvider).watchDetailedLog(pluginId),
    );
