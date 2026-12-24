// Tests for the build flavour constants (add-open-distribution task 1.2).
//
// Run with no defines (what every build passes until task 1.3), and as the
// task's verify line:
//   flutter test test/flavour/flavour_test.dart \
//     --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false
// or with --dart-define=GOLPO_FLAVOUR=store --dart-define=GOLPO_STORE_SAFE=true.
// A disagreeing combination does not compile, so the run fails to load.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;

void main() {
  group('the agreement rule', () {
    String? problem(String flavour, {required bool safe, String repo = ''}) =>
        flavourDefinesProblem(
          flavour: flavour,
          storeSafe: safe,
          releasesRepo: repo,
        );

    test('store with safe mode on and open with it off agree', () {
      expect(problem('store', safe: true), isNull);
      expect(problem('open', safe: false), isNull);
      expect(problem('open', safe: false, repo: 'owner/name'), isNull);
    });

    test('an absent flavour is open: valid only with safe mode off', () {
      expect(problem('', safe: false), isNull);
      expect(problem('', safe: true), contains('GOLPO_STORE_SAFE=false'));
    });

    test('store with safe mode off names the inconsistency', () {
      expect(
        problem('store', safe: false),
        allOf(contains('GOLPO_FLAVOUR=store'), contains('GOLPO_STORE_SAFE')),
      );
    });

    test('open with safe mode on names the inconsistency', () {
      expect(
        problem('open', safe: true),
        allOf(contains('GOLPO_FLAVOUR=open'), contains('GOLPO_STORE_SAFE')),
      );
    });

    test('a releases repository in a store build is refused', () {
      expect(
        problem('store', safe: true, repo: 'owner/name'),
        contains('GOLPO_RELEASES_REPO'),
      );
    });

    test('an unknown flavour is refused with the valid names', () {
      for (final name in ['Store', 'OPEN', 'dev', ' store', 'store ']) {
        for (final safe in [true, false]) {
          expect(
            problem(name, safe: safe),
            contains('valid flavours: store, open'),
            reason: '"$name" safe=$safe',
          );
        }
      }
    });
  });

  group('this build', () {
    test('compiled, so its defines agree', () {
      expect(golpoFlavourDefinesAgree, isTrue);
      expect(golpoFlavourDefinesCheck, 0);
      expect(
        flavourDefinesProblem(
          flavour: golpoFlavourDefine,
          storeSafe: golpoStoreSafe,
          releasesRepo: golpoReleasesRepoDefine,
        ),
        isNull,
      );
      expect(checkFlavourDefines, returnsNormally);
    });

    test('the flavour and the plugin host policy agree on store-safe', () {
      expect(golpoFlavour.storeSafe, golpoStoreSafe);
      expect(golpoFlavour == Flavour.store, golpoStoreSafe);
      expect(
        golpoFlavour,
        golpoFlavourDefine == 'store' ? Flavour.store : Flavour.open,
      );
      expect(golpoFlavourNamed, golpoFlavourDefine.isNotEmpty);
    });

    test('the releases repository is open only', () {
      if (golpoFlavour == Flavour.store) {
        expect(golpoReleasesRepo, isNull);
      } else {
        expect(
          golpoReleasesRepo,
          golpoReleasesRepoDefine.isEmpty ? isNull : golpoReleasesRepoDefine,
        );
      }
    });
  });

  group('one reader per define', () {
    final repo = Directory.current.parent;
    List<File> dartSources() => [
      for (final dir in [
        Directory('${repo.path}/app/lib'),
        for (final pkg in Directory('${repo.path}/packages').listSync())
          if (pkg is Directory) Directory('${pkg.path}/lib'),
      ])
        if (dir.existsSync())
          ...dir
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')),
    ];
    String rel(File f) => f.path.substring(repo.path.length + 1);
    List<String> readersOf(String define) => [
      for (final f in dartSources())
        if (RegExp("fromEnvironment\\(\\s*'$define'")
            .hasMatch(f.readAsStringSync()))
          rel(f),
    ];

    test('GOLPO_STORE_SAFE is read only by the plugin host policy', () {
      expect(readersOf('GOLPO_STORE_SAFE'), [
        'packages/golpo_plugin_host/lib/src/policy.dart',
      ]);
    });

    test('GOLPO_FLAVOUR and GOLPO_RELEASES_REPO are read only here', () {
      expect(readersOf('GOLPO_FLAVOUR'), ['app/lib/flavour/flavour.dart']);
      expect(readersOf('GOLPO_RELEASES_REPO'), [
        'app/lib/flavour/flavour.dart',
      ]);
    });

    test('the plugin host never imports the app', () {
      final host = Directory('${repo.path}/packages/golpo_plugin_host/lib');
      for (final f in host.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        expect(
          f.readAsStringSync(),
          isNot(contains('package:golpo/')),
          reason: rel(f),
        );
      }
    });

    test('flavour.dart declares no top-level variable: constants only', () {
      final source = File('lib/flavour/flavour.dart').readAsStringSync();
      expect(
        RegExp(r'^(var|final|late|static)\b', multiLine: true).hasMatch(source),
        isFalse,
      );
    });

    test('main checks the defines before anything else', () {
      final source = File('lib/main.dart').readAsStringSync();
      expect(
        source,
        contains(
          'Future<void> main() async {\n'
          '  checkFlavourDefines();\n',
        ),
      );
    });
  });

  group('a disagreeing build does not compile', () {
    // Compiles test/flavour/flavour_probe.dart to kernel with each set of
    // defines; about 3 s each, run together.
    final dart = _dartExecutable();

    Future<ProcessResult> compile(List<String> defines, String out) =>
        Process.run(dart.first, [
          ...dart.skip(1),
          'compile',
          'kernel',
          for (final d in defines) '-D$d',
          '-o',
          out,
          'test/flavour/flavour_probe.dart',
        ]);

    test('store/off, open/on, absent/on, unknown names and a store releases '
        'repository fail; the agreeing sets compile', () async {
      final tmp = Directory.systemTemp.createTempSync('golpo_flavour_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      const failing = [
        ['GOLPO_FLAVOUR=store', 'GOLPO_STORE_SAFE=false'],
        ['GOLPO_FLAVOUR=store'],
        ['GOLPO_FLAVOUR=open', 'GOLPO_STORE_SAFE=true'],
        ['GOLPO_STORE_SAFE=true'],
        ['GOLPO_FLAVOUR=Store', 'GOLPO_STORE_SAFE=true'],
        ['GOLPO_FLAVOUR=beta', 'GOLPO_STORE_SAFE=false'],
        [
          'GOLPO_FLAVOUR=store',
          'GOLPO_STORE_SAFE=true',
          'GOLPO_RELEASES_REPO=owner/name',
        ],
      ];
      const passing = [
        <String>[],
        ['GOLPO_FLAVOUR=open', 'GOLPO_STORE_SAFE=false'],
        ['GOLPO_FLAVOUR=store', 'GOLPO_STORE_SAFE=true'],
        [
          'GOLPO_FLAVOUR=open',
          'GOLPO_STORE_SAFE=false',
          'GOLPO_RELEASES_REPO=owner/name',
        ],
      ];
      final all = [...failing, ...passing];
      final results = await Future.wait([
        for (var i = 0; i < all.length; i++)
          compile(all[i], '${tmp.path}/probe_$i.dill'),
      ]);
      for (var i = 0; i < all.length; i++) {
        final r = results[i];
        final output = '${r.stdout}${r.stderr}';
        if (i < failing.length) {
          expect(r.exitCode, isNot(0), reason: '${all[i]} compiled');
          expect(
            output,
            contains('GOLPO_STORE_SAFE / GOLPO_RELEASES_REPO disagree'),
            reason: '${all[i]}: $output',
          );
        } else {
          expect(r.exitCode, 0, reason: '${all[i]}: $output');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}

/// The Dart command of the pinned toolchain: `fvm dart` where FVM is used
/// (tools/lib/toolchain.sh), otherwise the `dart` next to the running
/// Flutter, otherwise `dart` from PATH (the CI container).
List<String> _dartExecutable() {
  if (File('../.fvmrc').existsSync() &&
      Process.runSync('sh', ['-c', 'command -v fvm']).exitCode == 0) {
    return ['fvm', 'dart'];
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && File('$root/bin/dart').existsSync()) {
    return ['$root/bin/dart'];
  }
  return ['dart'];
}
