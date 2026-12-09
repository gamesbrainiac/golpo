// Build hook (Dart native assets): compiles the vendored quickjs-ng engine
// into a dynamic library bundled with the app (design D1 of add-plugin-runtime).
//
// The target OS, architecture and SDK come from the Dart or Flutter build that
// invokes the hook (macOS, Android arm64-v8a / armeabi-v7a / x86_64, iOS
// device and simulator, Linux), so this file is target-generic. native_toolchain_c
// finds the C compiler: the Android NDK and Xcode for the matching targets, and
// clang or gcc from PATH on the host (see the package README).
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The asset id is `package:golpo_plugin_host/<assetName>`; it must equal the
/// library URI of the Dart file that declares the `@Native` externals.
const _assetName = 'src/native/quickjs_bindings.dart';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final os = input.config.code.targetOS;
    final flags = <String>[
      // Only symbols marked JS_EXTERN (default visibility) are exported.
      '-fvisibility=hidden',
      // Vendored code: do not fail or spam on its warnings.
      '-w',
      '-fstack-protector-strong',
      '-fno-strict-aliasing',
      if (os == OS.android) ...[
        // Hardening and Google Play's 16 KB page size requirement.
        '-Wl,-z,relro',
        '-Wl,-z,now',
        '-Wl,-z,max-page-size=16384',
        '-Wl,--gc-sections',
      ],
      if (os == OS.linux) ...[
        '-Wl,-z,relro',
        '-Wl,-z,now',
        '-Wl,--gc-sections',
      ],
      if (os == OS.macOS || os == OS.iOS) '-Wl,-dead_strip',
    ];

    await CBuilder.library(
      name: 'quickjs',
      assetName: _assetName,
      sources: ['native/quickjs/quickjs-amalgam.c', 'native/golpo_qjs.c'],
      includes: ['native', 'native/quickjs'],
      // QJS_BUILD_LIBC is deliberately not defined: no std/os modules, no file
      // or process access. See native/quickjs/VERSION.
      defines: {
        // Makes JS_EXTERN export the public API despite -fvisibility=hidden.
        'BUILDING_QJS_SHARED': null,
        if (os == OS.linux) '_FORTIFY_SOURCE': '2',
      },
      libraries: [if (os == OS.linux) 'm'],
      flags: flags,
      std: 'gnu11',
      optimizationLevel: OptimizationLevel.o2,
    ).run(input: input, output: output);
  });
}
