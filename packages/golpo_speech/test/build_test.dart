// How the library is built: the pinned source, the targets and the compiler. Needs neither the library nor Rust.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../hook/src/rust_build.dart';

void main() {
  final package = Directory('native').existsSync()
      ? '.'
      : 'packages/golpo_speech';

  group('the vendored TinyASR', () {
    final root = p.join(package, 'native/tinyasr');
    test('is the pinned source, file for file', () {
      final wanted = {
        for (final line in File(p.join(root, 'SHA256SUMS')).readAsLinesSync())
          line.substring(66): line.substring(0, 64),
      };
      final found = {
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File)
            p.posix.joinAll(p.split(p.relative(file.path, from: root))):
                '${sha256.convert(file.readAsBytesSync())}',
      }..removeWhere((name, _) => name == 'SHA256SUMS' || name == 'VERSION');
      expect(found, wanted);
      expect(wanted.length, greaterThan(20));
    });

    test('has the Apache licence, no dependency and no build script', () {
      final licence = File(p.join(root, 'LICENSE')).readAsStringSync();
      expect(licence, contains('Apache License'));
      final cargo = File(p.join(root, 'Cargo.toml')).readAsStringSync();
      expect(cargo, contains('license = "Apache-2.0"'));
      expect(cargo, isNot(matches(RegExp(r'^build\s*=', multiLine: true))));
      final dependencies = RegExp(
        r'^\[dependencies\]\n([^\[]*)',
        multiLine: true,
      ).firstMatch(cargo)!.group(1)!;
      expect(dependencies.trim(), isEmpty);
    });
  });

  group('the compiler', () {
    test('has one pinned version with a checked download for every part', () {
      final tools = p.join(package, '../../tools');
      final version = pinnedRust(
        File(p.join(tools, 'versions.env')).readAsStringSync(),
      );
      final sums = File(p.join(tools, 'container/checksums.txt'))
          .readAsStringSync();
      for (final part in [
        'rustc-aarch64-apple-darwin',
        'rustc-x86_64-unknown-linux-gnu',
        'rust-std-aarch64-apple-darwin',
        'rust-std-x86_64-unknown-linux-gnu',
        'rust-std-aarch64-linux-android',
        'rust-std-aarch64-apple-ios',
        'rust-std-aarch64-apple-ios-sim',
      ]) {
        expect(
          sums,
          matches(
            RegExp(
              '^$part $version any [0-9a-f]{64} https://static\\.rust-lang\\.org/',
              multiLine: true,
            ),
          ),
          reason: part,
        );
      }
      expect(() => pinnedRust('NODE_VERSION=1.2.3\n'), throwsStateError);
    });

    test('counts only when its installation was completed', () {
      final home = Directory.systemTemp.createTempSync('golpo-rust-');
      addTearDown(() => home.deleteSync(recursive: true));
      final places = [toolchainPlaces('1.2.3', home.path).first];
      expect(findToolchain(places), isNull);
      final folder = Directory(p.join(home.path, '.cache/golpo/rust/1.2.3'))
        ..createSync(recursive: true);
      expect(findToolchain(places), isNull);
      File(p.join(folder.path, toolchainMark)).createSync();
      expect(findToolchain(places), places.single);
      expect(toolchainPlaces('1.2.3', null), hasLength(1));
    });

    test('is asked for in a sentence that says what to do', () {
      final sentence = missingToolchain('1.2.3');
      expect(sentence, startsWith('Rust 1.2.3 is not installed.'));
      expect(sentence, contains('make setup'));
      expect(
        File(p.join(package, '../../tools/container/install-rust.sh'))
            .existsSync(),
        isTrue,
      );
    });
  });

  test('the targets with a recogniser, and those without', () {
    String? target(OS os, Architecture architecture, [IOSSdk? sdk]) =>
        rustTargetFor(os, architecture, sdk);
    expect(target(OS.android, Architecture.arm64), 'aarch64-linux-android');
    expect(target(OS.android, Architecture.arm), isNull);
    expect(target(OS.android, Architecture.x64), isNull);
    expect(
      target(OS.iOS, Architecture.arm64, IOSSdk.iPhoneOS),
      'aarch64-apple-ios',
    );
    expect(
      target(OS.iOS, Architecture.arm64, IOSSdk.iPhoneSimulator),
      'aarch64-apple-ios-sim',
    );
    expect(target(OS.iOS, Architecture.x64, IOSSdk.iPhoneSimulator), isNull);
    expect(target(OS.macOS, Architecture.arm64), 'aarch64-apple-darwin');
    expect(target(OS.linux, Architecture.x64), 'x86_64-unknown-linux-gnu');
    expect(target(OS.linux, Architecture.arm64), isNull);
  });
}
