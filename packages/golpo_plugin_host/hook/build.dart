// Build hook (Dart native assets): compiles the vendored quickjs-ng engine
// and the sandbox shim (native/golpo_qjs.c) into a dynamic library bundled with
// the app (design D1 of add-plugin-runtime).
//
// The target OS, architecture and SDK come from the Dart or Flutter build that
// invokes the hook (macOS, Android arm64-v8a / armeabi-v7a / x86_64, iOS
// device and simulator, Linux), so this file is target-generic. native_toolchain_c
// finds the C compiler: the Android NDK and Xcode for the matching targets, and
// clang or gcc from PATH on the host (see the package README).
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The asset id is `package:golpo_plugin_host/<assetName>`. The generated
/// bindings (lib/src/native/golpo_qjs_bindings.g.dart) name it in their
/// `@DefaultAsset` annotation, set by `assetId` in tool/ffigen.dart; keep the
/// three in step.
const _assetName = 'src/native/quickjs_bindings.dart';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final os = input.config.code.targetOS;
    final exportsList = input.packageRoot.resolve('native/exports.map');
    final flags = <String>[
      // Hidden by default: only the golpo_qjs_* functions of the shim, which
      // are marked visibility("default"), are exported. BUILDING_QJS_SHARED
      // is deliberately NOT defined, so every quickjs-ng JS_* symbol stays
      // hidden too (tool/check_exports.sh asserts this).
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
        // Second line behind -fvisibility=hidden: export golpo_qjs_* only.
        '-Wl,--version-script=${exportsList.toFilePath()}',
      ],
      if (os == OS.linux) ...[
        '-Wl,-z,relro',
        '-Wl,-z,now',
        '-Wl,--gc-sections',
        '-Wl,--version-script=${exportsList.toFilePath()}',
      ],
      if (os == OS.macOS || os == OS.iOS) ...[
        '-Wl,-dead_strip',
        // Second line behind -fvisibility=hidden: export golpo_qjs_* only.
        '-Wl,-exported_symbol,_golpo_qjs_*',
      ],
    ];

    await CBuilder.library(
      name: 'quickjs',
      assetName: _assetName,
      sources: ['native/quickjs/quickjs-amalgam.c', 'native/golpo_qjs.c'],
      includes: ['native', 'native/quickjs'],
      // QJS_BUILD_LIBC is deliberately not defined: no std/os modules, no file
      // or process access. BUILDING_QJS_SHARED is not defined either, so the
      // engine's JS_* API is not exported. See native/quickjs/VERSION.
      defines: {if (os == OS.linux) '_FORTIFY_SOURCE': '2'},
      // QuickJS uses libm (scalbn, pow, fmod...). Bionic does not pull it in
      // through libc: without it the library fails to load on a real Android
      // device ("cannot locate symbol scalbn"), found on the owner's tablet.
      libraries: [if (os == OS.linux || os == OS.android) 'm'],
      flags: flags,
      std: 'gnu11',
      optimizationLevel: OptimizationLevel.o2,
    ).run(input: input, output: output);
  });
}
