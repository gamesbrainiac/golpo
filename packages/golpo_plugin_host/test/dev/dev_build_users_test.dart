// Who may ask for a development build (add-reference-plugins design D9, task
// 6.4). A development build trusts the mock store's CA and lets its name
// resolve to a private address, so every file of the repository that names
// the switches, or a way to get them, is on the list below with a reason.
//
// A name on the list is not enough where a build can be started: there the
// NUMBER of lines is fixed as well, so a second use in the Makefile fails too.
// This finds mistakes, not a person who hides the name on purpose; for that
// the finished release files are scanned (tools/guardrails/no-dev-trust.sh).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The defines, the script that writes them (with and without `.sh`), its
/// Makefile target, and the switch that makes the emulator's test copy ask it.
final _names = RegExp(
  r'GOLPO_DEV_|build-dev\b|build-android-dev|E2E_MOCK_STORE',
);

/// Files that name them: how many lines do (null where nothing can start a
/// build: code that reads a define, and tests), and why.
const _allowed = <String, (int?, String)>{
  // Starts or configures builds.
  'Makefile': (4, 'build-android-dev: .PHONY, comment, target, recipe'),
  'app/android/app/build.gradle.kts': (6, 'reads them, debug builds only'),
  'tools/android/build-dev.sh': (10, 'the one script that writes them'),
  'tools/e2e-android/build.sh': (4, 'the debug test copy for the emulator'),
  'tools/e2e-android/run.mjs': (1, 'asks for it with TARGET=emulator only'),
  'tools/test.sh': (10, 'test runs; no app is built'),
  'tools/guardrails/no-dev-trust.sh': (1, 'a comment: the build it refuses'),
  'tools/release/secrets-policy.mjs': (1, 'the name of a public value'),
  'tools/test/steps/e2e-journeys.steps.js': (1, 'a test run'),
  // Reads a define or explains one; none of these can set it.
  'app/android/app/src/debug/AndroidManifest.xml': (null, 'a comment'),
  'app/android/app/src/debug/kotlin/me/nafiulis/golpo/downloads/'
      'DevHostExemptions.kt': (
    null,
    'debug source set',
  ),
  'app/android/app/src/debug/res/xml/network_security_config.xml': (
    null,
    'debug source set',
  ),
  'app/integration_test/support/mock_store_access.dart': (null, 'a comment'),
  'app/ios/Runner/Downloads/DevHostExemption.swift': (null, 'inside #if DEBUG'),
  'app/lib/features/plugins/sign_in/sign_in_controller.dart': (
    null,
    'a comment',
  ),
  'app/lib/platform/downloads/android_transfer_engine.dart': (
    null,
    'a comment',
  ),
  'app/lib/platform/downloads/dev_hosts_channel.dart': (null, 'a comment'),
  'app/lib/platform/downloads/ios_transfer_engine.dart': (null, 'a comment'),
  'packages/golpo_plugin_host/lib/src/install/package_fetch.dart': (
    null,
    'a comment',
  ),
  'packages/golpo_plugin_host/lib/src/policy.dart': (
    null,
    'the constants that read the defines',
  ),
  'packages/golpo_plugin_host/lib/src/services/dev_hosts.dart': (
    null,
    'the development code itself',
  ),
  'packages/golpo_plugin_host/lib/src/services/host_services_directory.dart': (
    null,
    'a comment',
  ),
  'packages/golpo_plugin_host/lib/src/services/secure_http_client.dart': (
    null,
    'a comment',
  ),
  'packages/golpo_plugin_host/lib/src/testing/https_harness.dart': (
    null,
    'a comment',
  ),
  // Tests.
  'app/test/e2e/mock_store_on_host.dart': (null, 'what its tests share'),
  'app/test/features/plugins/sign_in/dev_presenter_test.dart': (null, 'a test'),
  'app/test/platform/downloads/android_dev_hosts_test.dart': (null, 'a test'),
  'app/test/platform/downloads/ios_dev_hosts_test.dart': (null, 'a test'),
  'packages/golpo_plugin_host/test/dev/dev_build_users_test.dart': (
    null,
    'this list',
  ),
  'packages/golpo_plugin_host/test/dev/dev_hosts_test.dart': (null, 'a test'),
  'packages/golpo_plugin_host/test/dev/dev_package_fetch_test.dart': (
    null,
    'a test',
  ),
  'packages/golpo_plugin_host/test/support/fake_release_server.dart': (
    null,
    'a comment',
  ),
  'tools/android/test/build_android_test.sh': (null, 'a test'),
  'tools/ci/test/no-torrent-tests.test.mjs': (null, 'a test'),
  'tools/e2e-android/test/run.test.mjs': (null, 'a test'),
};

/// Text that nothing runs: documents, and the project's planning settings.
bool _isProse(String path) =>
    path.endsWith('.md') || path == 'openspec/config.yaml';

/// What is wrong with [files] (path to content), one line for each problem.
List<String> _problems(Map<String, String> files) {
  final problems = <String>[];
  final seen = <String>{};
  files.forEach((path, text) {
    if (_isProse(path)) return;
    final lines = text.split('\n').where(_names.hasMatch).length;
    if (lines == 0) return;
    seen.add(path);
    final entry = _allowed[path];
    if (entry == null) {
      problems.add('$path names a development build and is not on the list');
    } else if (entry.$1 != null && entry.$1 != lines) {
      problems.add('$path names it on $lines lines, not on ${entry.$1}');
    }
  });
  for (final path in _allowed.keys) {
    if (!seen.contains(path)) problems.add('$path is listed without need');
  }
  return problems;
}

Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (!File('${dir.path}/openspec/config.yaml').existsSync()) {
    if (dir.parent.path == dir.path) fail('repository root not found');
    dir = dir.parent;
  }
  return dir;
}

/// Every file git tracks, and the new ones it does not ignore.
Map<String, String> _repositoryFiles() {
  final root = _repoRoot().path;
  final listed = Process.runSync('git', [
    '-C',
    root,
    'ls-files',
    '-z',
    '--cached',
    '--others',
    '--exclude-standard',
  ], stdoutEncoding: utf8);
  expect(listed.exitCode, 0, reason: '${listed.stderr}');
  return {
    for (final path in (listed.stdout as String).split('\x00'))
      if (path.isNotEmpty &&
          FileSystemEntity.typeSync('$root/$path', followLinks: false) ==
              FileSystemEntityType.file)
        path: latin1.decode(File('$root/$path').readAsBytesSync()),
  };
}

void main() {
  late final files = _repositoryFiles();

  /// The problems after [text] is added to the end of the file at [path].
  List<String> after(String path, String text) =>
      _problems({...files, path: '${files[path] ?? ''}\n$text\n'});

  test('nothing but the listed files names a development build', () {
    expect(files.length, greaterThan(1000));
    expect(files.keys, contains('.github/workflows/ci.yml'));
    expect(_problems(files), isEmpty);
  });

  group('is found:', () {
    test('the defines fed into a release script through a variable', () {
      expect(
        after(
          'tools/release/build-store.sh',
          r'extra="$("$REPO_ROOT/tools/android/build-dev.sh" --defines)"',
        ),
        [contains('tools/release/build-store.sh')],
      );
    });

    test('a new Makefile target that calls --defines', () {
      expect(
        after(
          'Makefile',
          'release-x:\n\tflutter build apk '
              r'$$(tools/android/build-dev.sh --defines)',
        ),
        [contains('Makefile names it on 5 lines, not on 4')],
      );
    });

    test('the script named through a variable, without its ending', () {
      expect(after('Makefile', 'S := build-dev'), hasLength(1));
    });

    test("the emulator's switch, a define or the target in another file", () {
      for (final (path, text) in [
        ('.github/workflows/ci.yml', 'run: make build-android-dev'),
        ('app/ios/Flutter/Release.xcconfig', 'X=GOLPO_DEV_HOSTS=true'),
        ('tools/release/new.mjs', "env: { E2E_MOCK_STORE: '1' }"),
        ('app/new.properties', 'dart-defines=GOLPO_DEV_CA_PEM'),
      ]) {
        expect(after(path, text), [contains(path)], reason: text);
      }
    });
  });

  test('an entry that is no longer needed is found', () {
    expect(_problems({...files}..remove('tools/test.sh')), [
      'tools/test.sh is listed without need',
    ]);
  });
}
