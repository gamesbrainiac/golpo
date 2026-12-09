/// Entry point for all shared domain step definitions.
///
/// Add a function `void registerXxxSteps(StepRegistry registry)` in a file
/// next to this one and call it from [buildDomainRegistry].
library;

import 'plugin_package_steps.dart';
import 'library_persistence_steps.dart';
import 'registry.dart';

/// Builds the registry used to run `@domain` features.
StepRegistry buildDomainRegistry() {
  final registry = StepRegistry();
  registerPluginPackageSteps(registry);
  registerLibraryPersistenceSteps(registry);
  return registry;
}
