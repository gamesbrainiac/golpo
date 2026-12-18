import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';

/// The update seam of the production port; null when the port does not
/// offer one (a store build still gets one, but it reports nothing).
final pluginUpdatePortProvider = Provider<PluginUpdatePort?>((ref) {
  final port = ref.watch(pluginHostPortProvider);
  final Object any = port;
  return any is PluginUpdatePort ? any : null;
});

/// Update facts per plugin id. An unreadable host leaves it empty.
final pluginUpdatesProvider =
    StreamProvider.autoDispose<Map<String, PluginUpdateInfo>>((ref) {
      final port = ref.watch(pluginUpdatePortProvider);
      if (port == null) return Stream.value(const {});
      return reloadingStream(port.updateChanges, port.updateInfo);
    });

/// The update facts of one plugin; null when it has no update controls.
final pluginUpdateProvider = Provider.autoDispose
    .family<PluginUpdateInfo?, String>(
      (ref, pluginId) => ref.watch(pluginUpdatesProvider).value?[pluginId],
    );

/// Runs the host's scheduled update check once when the Plugins list is
/// opened (the host still applies the daily limit and the Wi-Fi rule). No
/// other moment starts a check.
final pluginUpdateCheckOnOpenProvider = FutureProvider.autoDispose<void>((
  ref,
) async {
  final port = ref.read(pluginUpdatePortProvider);
  if (port == null) return;
  try {
    await port.checkScheduled();
  } on Object {
    // Nothing is shown for a check that could not run.
  }
});
