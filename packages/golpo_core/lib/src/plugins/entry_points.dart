/// The entry points a plugin implements for each capability (plugin-host-api
/// spec, "Entry points are gated by capability").
library;

import 'plugin_manifest.dart';

/// Entry point names per capability, as the bundle defines them.
extension PluginCapabilityEntryPoints on PluginCapability {
  /// The entry points a plugin declaring this capability must define, in the
  /// order the spec lists them.
  List<String> get entryPoints => switch (this) {
    PluginCapability.search => const ['search', 'getDetails'],
    PluginCapability.source => const ['getDownload'],
    PluginCapability.account => const [
      'signIn',
      'signOut',
      'getAccount',
      'acquire',
    ],
    PluginCapability.metadata => const ['lookupMetadata'],
    PluginCapability.progressSync => const ['pushProgress', 'pullProgress'],
    PluginCapability.texts => const ['searchTexts', 'getTextDownload'],
  };
}

/// Every entry point required by [capabilities], each once, in capability
/// order then spec order.
List<String> requiredEntryPoints(Iterable<PluginCapability> capabilities) => [
  ...{for (final c in capabilities) ...c.entryPoints},
];
