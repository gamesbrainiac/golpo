import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

String? _unavailableReason;

/// Makes the plugin host of the scenario's app fail to start with [reason].
void failPluginHostStart(String reason) {
  _unavailableReason = reason;
  addTearDown(() => _unavailableReason = null);
}

/// Whether the scenario's plugin host fails to start.
bool get pluginHostStartFails => _unavailableReason != null;

/// The provider overrides the scenario's plugin host asks for (none when it
/// has no special start).
List<Override> pluginHostOverrides() => [
  if (_unavailableReason case final reason?)
    pluginHostProvider.overrideWith(
      (ref) async => PluginHostUnavailable(reason),
    ),
];
