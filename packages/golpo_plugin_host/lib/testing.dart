/// TEST SUPPORT ONLY. A real [PluginHost] over a headless device, a hermetic
/// HTTPS world and the bundled Open Library plugin answered by its recorded
/// fixtures (`import 'package:golpo_plugin_host/testing.dart';`). Not exported
/// from `golpo_plugin_host.dart`; production code must not import it.
library;

export 'src/runtime/plugin_runtime.dart' show PluginRuntimeTesting;
export 'src/runtime/plugin_scheduler.dart' show PluginSchedulerTesting;
export 'src/runtime/plugin_worker.dart' show WorkerStall;
export 'src/runtime/quickjs_sandbox.dart' show QuickJsSandbox;
export 'src/testing/host_world.dart';
export 'src/testing/https_harness.dart';
export 'src/testing/open_library_world.dart';
export 'src/testing/secret_leak_lab.dart';
export 'src/testing/secret_wipe_world.dart';
