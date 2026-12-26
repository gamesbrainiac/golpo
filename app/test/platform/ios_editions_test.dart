// The two iOS editions (task 1.5 of add-open-distribution) as far as the
// source tree shows them: one Xcode scheme and one pair of configurations per
// edition, each edition's bundle ids and names, the same minimum iOS version,
// and nothing that needs an Apple account. On a Mac with Xcode the last test
// also asks Xcode what each edition resolves to (tools/release/print-bundle-ids.sh,
// builds nothing). What the built bundles contain is `make build-ios-store` and
// `make build-ios-open`; how they install is the owner's device check.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory _repo() {
  var d = Directory.current.absolute;
  while (!File('${d.path}/Makefile').existsSync()) {
    d = d.parent;
  }
  return d;
}

String _read(String path) => File('${_repo().path}/$path').readAsStringSync();

String _env(String key) => RegExp(
  '^$key=(.*)\$',
  multiLine: true,
).firstMatch(_read('tools/versions.env'))!.group(1)!;

/// The `buildSettings` of the configuration [name] of the target or project
/// whose Info.plist is [plist] (null: the project itself, which has none).
String _config(String project, String name, String? plist) {
  final all = RegExp(
    r'isa = XCBuildConfiguration;((?:(?!isa = ).)*?)\n\t\t\tname = "?' +
        name +
        r'"?;',
    dotAll: true,
  ).allMatches(project).map((m) => m.group(1)!);
  return all.firstWhere(
    (c) => plist == null
        ? !c.contains('INFOPLIST_FILE') && !c.contains('TEST_HOST')
        : c.contains('INFOPLIST_FILE = $plist;'),
    orElse: () => fail('no configuration $name for ${plist ?? 'the project'}'),
  );
}

void main() {
  final project = _read('app/ios/Runner.xcodeproj/project.pbxproj');
  const editions = {
    'store': (suffix: '', name: 'Golpo', other: 'open'),
    'open': (suffix: '.open', name: 'Golpo Open', other: 'store'),
  };

  for (final MapEntry(key: edition, value: e) in editions.entries) {
    group('the $edition edition', () {
      test('has its scheme, built with its own two configurations', () {
        final scheme = _read(
          'app/ios/Runner.xcodeproj/xcshareddata/xcschemes/$edition.xcscheme',
        );
        final names = RegExp(r'buildConfiguration = "([^"]*)"')
            .allMatches(scheme)
            .map((m) => m.group(1))
            .toSet();
        expect(names, {'Debug-$edition', 'Release-$edition'});
        expect(scheme, contains('BlueprintName = "Runner"'));
      });

      test('its xcconfigs include the Flutter ones and carry the identity', () {
        final identity = _read('app/ios/Flutter/${_cap(edition)}.xcconfig');
        expect(
          identity,
          matches(
            RegExp(
              '^GOLPO_BUNDLE_ID_SUFFIX =[ ]?${RegExp.escape(e.suffix)}\$',
              multiLine: true,
            ),
          ),
        );
        expect(identity, contains('GOLPO_DISPLAY_NAME = ${e.name}\n'));
        for (final mode in ['Debug', 'Release']) {
          expect(
            _read('app/ios/Flutter/$mode-$edition.xcconfig'),
            '#include "$mode.xcconfig"\n#include "${_cap(edition)}.xcconfig"\n',
          );
        }
      });

      test('the suffix and name agree with tools/versions.env and Android', () {
        final id = _env(edition == 'store' ? 'APP_ID' : 'APP_ID_OPEN');
        expect(id, 'me.nafiulis.golpo${e.suffix}');
        final gradle = _read('app/android/app/build.gradle.kts');
        expect(
          gradle,
          contains(edition == 'store' ? '"Golpo"' : '"Golpo Open"'),
        );
      });

      for (final mode in ['Debug', 'Release']) {
        test('$mode-$edition: app and extension take the edition from the '
            'xcconfig, nothing is set per target', () {
          for (final plist in [
            'Runner/Info.plist',
            'GolpoDownloadsActivity/Info.plist',
          ]) {
            final settings = _config(project, '$mode-$edition', plist);
            expect(
              settings,
              contains(
                'baseConfigurationReference = '
                '${_ref(project, '$mode-$edition.xcconfig')}',
              ),
              reason: plist,
            );
            expect(settings, isNot(contains('GOLPO_BUNDLE_ID_SUFFIX =')));
            expect(settings, isNot(contains('GOLPO_DISPLAY_NAME =')));
            expect(
              settings,
              contains(
                plist.startsWith('Runner')
                    ? r'PRODUCT_BUNDLE_IDENTIFIER = "me.nafiulis.golpo$(GOLPO_BUNDLE_ID_SUFFIX)";'
                    : r'PRODUCT_BUNDLE_IDENTIFIER = "me.nafiulis.golpo$(GOLPO_BUNDLE_ID_SUFFIX).LiveActivity";',
              ),
            );
          }
          // The project's own settings still carry the minimum version.
          expect(
            _config(project, '$mode-$edition', null),
            contains(
              'IPHONEOS_DEPLOYMENT_TARGET = ${_env('IOS_MIN_VERSION')};',
            ),
          );
        });
      }
    });
  }

  test(
    'the app and the extension are named from the edition, not literally',
    () {
      for (final plist in [
        'app/ios/Runner/Info.plist',
        'app/ios/GolpoDownloadsActivity/Info.plist',
      ]) {
        expect(
          _read(plist),
          matches(
            RegExp(
              r'<key>CFBundleDisplayName</key>\s*'
              r'<string>\$\(GOLPO_DISPLAY_NAME\)</string>',
            ),
          ),
          reason: plist,
        );
      }
    },
  );

  test(
    'the base configurations (the Runner scheme) stay the store edition',
    () {
      for (final mode in ['Debug', 'Release', 'Profile']) {
        for (final plist in [
          'Runner/Info.plist',
          'GolpoDownloadsActivity/Info.plist',
        ]) {
          final settings = _config(project, mode, plist);
          expect(settings, contains('GOLPO_BUNDLE_ID_SUFFIX = "";'));
          expect(settings, contains('GOLPO_DISPLAY_NAME = Golpo;'));
        }
      }
    },
  );

  test('every edition and base configuration uses the same minimum iOS', () {
    final targets = RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);')
        .allMatches(project)
        .map((m) => m.group(1))
        .toSet();
    expect(targets, {_env('IOS_MIN_VERSION')});
    expect(_env('IOS_MIN_VERSION'), '16.1');
  });

  test('nothing in the edition files needs an Apple account', () {
    final files = [
      for (final f in Directory(
        '${_repo().path}/app/ios',
      ).listSync(recursive: true, followLinks: false).whereType<File>())
        if (!f.path.contains('/ephemeral/') &&
            (f.path.endsWith('.xcconfig') || f.path.endsWith('.xcscheme')))
          f,
    ];
    expect(files.length, greaterThanOrEqualTo(11));
    for (final f in files) {
      final text = f.readAsStringSync();
      for (final key in [
        'DEVELOPMENT_TEAM',
        'PROVISIONING_PROFILE',
        'CODE_SIGN_ENTITLEMENTS',
        'CODE_SIGN_IDENTITY',
        'aps-environment',
      ]) {
        expect(text, isNot(contains(key)), reason: '${f.path}: $key');
      }
    }
  });

  test(
    'Xcode resolves the two editions to their own ids and names '
    '(Mac with Xcode)',
    () async {
      final run = await Process.run('bash', [
        '${_repo().path}/tools/release/print-bundle-ids.sh',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
      expect((run.stdout as String).trim().split('\n'), [
        'store app me.nafiulis.golpo Golpo',
        'store extension me.nafiulis.golpo.LiveActivity Golpo',
        'open app me.nafiulis.golpo.open Golpo Open',
        'open extension me.nafiulis.golpo.open.LiveActivity Golpo Open',
      ]);
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: !Platform.isMacOS || !_hasXcode() ? 'needs macOS with Xcode' : false,
  );
}

String _cap(String s) => s[0].toUpperCase() + s.substring(1);

/// The object id of the file reference named [file] in the project.
String _ref(String project, String file) => RegExp(
  r'(\w{24}) /\* ' + RegExp.escape(file) + r' \*/ = \{isa = PBXFileReference',
).firstMatch(project)!.group(1)!;

bool _hasXcode() {
  try {
    return Process.runSync('xcodebuild', ['-version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
