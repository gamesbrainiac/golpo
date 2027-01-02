import 'dart:io';

import 'package:code_assets/code_assets.dart';

/// The file that tools/container/install-rust.sh writes last. A folder without it is an installation that was cut off.
const toolchainMark = 'golpo-toolchain.txt';

/// Rust's name for a target, or null where Golpo builds no recogniser: 32-bit and Intel Android, the iPhone simulator of an
/// Intel Mac, and other computers.
String? rustTargetFor(OS os, Architecture architecture, IOSSdk? sdk) {
  if (os == OS.linux && architecture == Architecture.x64) {
    return 'x86_64-unknown-linux-gnu';
  }
  if (architecture != Architecture.arm64) return null;
  return switch (os) {
    OS.android => 'aarch64-linux-android',
    OS.iOS =>
      sdk == IOSSdk.iPhoneSimulator
          ? 'aarch64-apple-ios-sim'
          : 'aarch64-apple-ios',
    OS.macOS => 'aarch64-apple-darwin',
    _ => null,
  };
}

/// RUST_VERSION of tools/versions.env ([pins] is its text).
String pinnedRust(String pins) {
  final found = RegExp(
    r'^RUST_VERSION=(\d+\.\d+\.\d+)\b',
    multiLine: true,
  ).firstMatch(pins);
  if (found == null) throw StateError('tools/versions.env: no RUST_VERSION');
  return found.group(1)!;
}

/// Where tools/container/install-rust.sh puts the compiler: below [home] for a person, in /opt on the hosted build and in the
/// container. A Rust from Homebrew or rustup is never used: it could be any version.
List<Uri> toolchainPlaces(String version, String? home) => [
  if (home != null && home.isNotEmpty)
    Uri.directory('$home/.cache/golpo/rust/$version'),
  Uri.directory('/opt/golpo-rust/$version'),
];

/// The first of [places] with a complete compiler.
Uri? findToolchain(List<Uri> places) => places
    .where((place) => File.fromUri(place.resolve(toolchainMark)).existsSync())
    .firstOrNull;

/// What a person reads who builds without the compiler.
String missingToolchain(String version) =>
    'Rust $version is not installed. It builds the speech recogniser of Golpo. '
    'Run "make setup" once, or "sh tools/container/install-rust.sh" alone; '
    'it unpacks into ~/.cache/golpo/rust and changes nothing else.';

/// Compiles [native] with rustc itself. No Cargo: there is nothing to resolve or download, and no settings of this computer
/// (~/.cargo/config.toml) can change the result.
Future<void> buildLibrary({
  required Uri toolchain,
  required String target,
  required Uri native,
  required Uri work,
  required Uri library,
  required String linker,
  required List<String> linkerFlags,
  required Map<String, String> environment,
}) async {
  final tinyasr = work.resolve('libtinyasr.rlib').toFilePath();
  final common = [
    '--edition=2024',
    '--target=$target',
    '-Copt-level=3',
    '-Ccodegen-units=1',
    // A fault unwinds to the C interface, which catches it there (shim/lib.rs).
    '-Cpanic=unwind',
    // No path of this computer in the library.
    '--remap-path-prefix=${native.toFilePath()}=',
  ];
  Future<void> rustc(List<String> arguments) async {
    final result = await Process.run(
      toolchain.resolve('bin/rustc').toFilePath(),
      [...common, ...arguments],
      workingDirectory: native.toFilePath(),
      environment: environment,
    );
    if (result.exitCode != 0) {
      stderr.write(result.stderr);
      throw ProcessException(
        'rustc',
        arguments,
        'golpo_speech: the speech recogniser does not compile for $target',
        result.exitCode,
      );
    }
  }

  await rustc([
    '--crate-name=tinyasr',
    '--crate-type=rlib',
    '--cfg=feature="std"',
    // Vendored code: its warnings are not ours.
    '--cap-lints=allow',
    '-o',
    tinyasr,
    'tinyasr/src/lib.rs',
  ]);
  await rustc([
    '--crate-name=golpo_speech',
    '--crate-type=cdylib',
    '-Dwarnings',
    '--extern=tinyasr=$tinyasr',
    // Over both parts, so that what nobody calls goes away.
    '-Clto=fat',
    '-Cstrip=symbols',
    '-Clinker=$linker',
    for (final flag in linkerFlags) '-Clink-arg=$flag',
    '-o',
    library.toFilePath(),
    'shim/lib.rs',
  ]);
}
