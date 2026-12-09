/// Entry point for all shared domain step definitions.
///
/// Add a function `void registerXxxSteps(StepRegistry registry)` in a file
/// next to this one and call it from [buildDomainRegistry].
library;

import 'library_import_steps.dart';
import 'library_persistence_steps.dart';
import 'playback_engine_steps.dart';
import 'plugin_package_steps.dart';
import 'registry.dart';

/// Builds the registry used to run `@domain` features.
StepRegistry buildDomainRegistry() {
  final registry = StepRegistry();
  registerPlaybackEngineSteps(registry);
  registerPluginPackageSteps(registry);
  registerLibraryPersistenceSteps(registry);
  registerLibraryImportSteps(registry);
  return registry;
}
