/// FFI bindings of the QuickJS sandbox shim (`native/golpo_qjs.h`, task 2.3
/// of add-plugin-runtime). Not exported from the package barrel: only the
/// runtime layer (worker isolates, tasks 2.5 and later) may use them.
///
/// The `@Native` externals live in the ffigen-generated
/// `golpo_qjs_bindings.g.dart` (regenerate with `fvm dart run
/// tool/ffigen.dart`), whose `@DefaultAsset` is this library's URI,
/// `package:golpo_plugin_host/src/native/quickjs_bindings.dart`: the asset id
/// hook/build.dart registers for the native library. The library exports
/// only `golpo_qjs_*` symbols; no `JSValue` ever crosses the boundary.
library;

export 'golpo_qjs_bindings.g.dart';
