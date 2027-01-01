// Build hook (Dart native assets): builds TinyASR (native/tinyasr) and the C interface in front of it (native/shim) into ONE
// dynamic library (change follow-the-audio, D1). Gradle, Xcode and `dart test` all reach it the same way, through Flutter or
// Dart, which run it again only when one of the files it names has changed. Flutter puts the result into lib/arm64-v8a of the
// Android app and into the iPhone app as a framework, signed with the app.
//
// Without a library (see [rustTargetFor]) the app and the tests still build and run; the recogniser then says that this device
// has none.
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

import 'src/rust_build.dart';

/// The asset id is `package:golpo_speech/<assetName>`; lib/src/bindings.dart names it in its `@DefaultAsset`.
const _assetName = 'src/bindings.dart';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final target = rustTargetFor(
      code.targetOS,
      code.targetArchitecture,
      code.targetOS == OS.iOS ? code.iOS.targetSdk : null,
    );
    if (target == null) return;

    final pins = input.packageRoot.resolve('../../tools/versions.env');
    output.dependencies.add(pins);
    final version = pinnedRust(File.fromUri(pins).readAsStringSync());
    final places = toolchainPlaces(version, Platform.environment['HOME']);
    final toolchain = findToolchain(places);
    // A file that is not there makes the hook run every time, which is quick without a compiler: so it notices `make setup`.
    output.dependencies.add((toolchain ?? places.first).resolve(toolchainMark));
    if (toolchain == null) {
      if (code.targetOS == OS.android || code.targetOS == OS.iOS) {
        // An app without the recogniser must not be made by accident.
        throw BuildError(message: missingToolchain(version));
      }
      // Tests on this computer: those that need the library skip themselves and say why.
      stdout.writeln('golpo_speech: no library. ${missingToolchain(version)}');
      return;
    }

    final native = input.packageRoot.resolve('native/');
    output.dependencies.addAll([
      for (final file in Directory.fromUri(native).listSync(recursive: true))
        if (file is File) file.uri,
    ]);
    final library = input.outputDirectory.resolve(
      code.targetOS.dylibFileName('golpo_speech'),
    );
    await buildLibrary(
      toolchain: toolchain,
      target: target,
      native: native,
      work: input.outputDirectory,
      library: library,
      linker: _linker(code),
      linkerFlags: _linkerFlags(code),
      environment: {
        if (code.targetOS == OS.iOS)
          'IPHONEOS_DEPLOYMENT_TARGET': _plain(code.iOS.deploymentVersion),
        if (code.targetOS == OS.macOS)
          'MACOSX_DEPLOYMENT_TARGET': _plain(code.macOS.deploymentVersion),
      },
    );
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: _assetName,
        linkMode: DynamicLoadingBundled(),
        file: library,
      ),
    );
  });
}

String _plain(AppleVersion v) => '${v.major}.${v.minor}.${v.patch}';

/// The program that links: the NDK's clang, as Flutter names it, Xcode's `cc`, or clang on Linux (as for the plugin sandbox).
String _linker(CodeConfig code) {
  if (code.targetOS == OS.android) {
    final ndk = code.cCompiler?.compiler;
    if (ndk == null) {
      throw BuildError(message: 'golpo_speech: the Android NDK was not found.');
    }
    return ndk.toFilePath();
  }
  return code.targetOS == OS.linux ? 'clang' : 'cc';
}

List<String> _linkerFlags(CodeConfig code) => [
  if (code.targetOS == OS.android) ...[
    '--target=aarch64-linux-android${code.android.targetNdkApi}',
    // Google Play's 16 KB pages.
    '-Wl,-z,max-page-size=16384',
  ],
  if (code.targetOS == OS.android || code.targetOS == OS.linux)
    '-Wl,-soname,libgolpo_speech.so',
  if (code.targetOS == OS.iOS || code.targetOS == OS.macOS) ...[
    // Not the path of this computer; Flutter writes its own name into the space that is left.
    '-Wl,-install_name,@rpath/libgolpo_speech.dylib',
    '-Wl,-headerpad_max_install_names',
  ],
  if (code.targetOS == OS.iOS) '-Wl,-encryptable',
];
