// add-reference-plugins task 4.20 (design D9 points 1 and 2), the Dart,
// source and script half of the iOS development hosts:
// - the iOS engine's `start` map carries the development names and the
//   configured address ONLY in a build with `GOLPO_DEV_HOSTS` (this file
//   runs twice in `make check`: without the define in the app suite and
//   with it in tools/test.sh's development-hosts run);
// - by source, what keeps the Swift exemption out of release and profile
//   compiles: it lives inside `#if DEBUG` in `DevHostExemption.swift`, every
//   other reference to it is inside `#if DEBUG` too, only the Runner
//   target's Debug configuration sets the DEBUG condition, and no Release
//   or Profile setting, xcconfig or Info.plist names the development CA or
//   names;
// - `tools/ci/ios-sim-trust.sh`: `--dry-run` prints the simctl and hosts
//   commands and changes nothing; the real run (against a fake `xcrun`)
//   adds the CA to the booted simulator only and never runs sudo.
// The Swift case table is `make test-ios-rules` (DevHostChecks.swift, a
// DEBUG and a release compile, and the marker check of the release binary);
// what a simulator does (name lookup through /etc/hosts, the metrics'
// reported address, TLS against the simulator keychain) is the iOS
// journey's (task 6.7).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/dev_hosts_channel.dart';
import 'package:golpo/platform/downloads/ios_transfer_engine.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _channel = MethodChannel(nativeDownloadsChannelName);
const _root =
    '/var/mobile/Containers/Data/Application/0A1B2C3D-0000-4000-8000-000000000001/Library/Application Support/Downloads';
const _store = 'mock-store.golpo.test';
const _marker = 'golpo-dev-hosts-enabled-d9-4f2c81';
final _paths = DownloadPaths(_root);

TransferRequest _request({String url = 'https://$_store/files/c1.mp3'}) =>
    TransferRequest(
      entryId: 'entry-1',
      ordinal: 0,
      url: Uri.parse(url),
      partFile: _paths.partFile('entry-1', 0),
      expectedBytes: 10,
      allowlist: DomainAllowlist.parse(const [_store]),
    );

/// The repository root (tests run from `app/`).
Directory _repo() {
  var d = Directory.current.absolute;
  while (!File('${d.path}/Makefile').existsSync()) {
    d = d.parent;
  }
  return d;
}

String _read(String path) => File('${_repo().path}/$path').readAsStringSync();

/// The lines of Swift [source] that are compiled only when DEBUG is set:
/// inside an `#if DEBUG` branch (not its `#else`), at any depth.
List<bool> _debugOnly(String source) {
  final stack = <bool>[];
  final out = <bool>[];
  for (final raw in source.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('#if ')) {
      stack.add(line == '#if DEBUG');
      out.add(false);
      continue;
    }
    if (line == '#else' || line.startsWith('#elseif')) {
      if (stack.isNotEmpty) stack[stack.length - 1] = false;
      out.add(false);
      continue;
    }
    if (line == '#endif') {
      if (stack.isNotEmpty) stack.removeLast();
      out.add(false);
      continue;
    }
    out.add(stack.contains(true));
  }
  return out;
}

/// `devHostNames` of golpo_plugin_host (not exported), sorted, read from
/// its constants `devMockStoreHost` and `devFixtureHosts`.
List<String> _devHostNames({required bool fixtures}) {
  final source = _read(
    'packages/golpo_plugin_host/lib/src/services/dev_hosts.dart',
  );
  final store = RegExp(r"devMockStoreHost = '([^']+)'")
      .firstMatch(source)!
      .group(1)!;
  final list = RegExp(
    r'devFixtureHosts = \[(.*?)\];',
    dotAll: true,
  ).firstMatch(source)!.group(1)!;
  return [
    store,
    if (fixtures)
      for (final m in RegExp("'([^']+)'").allMatches(list)) m.group(1)!,
  ]..sort();
}

/// The `XCBuildConfiguration` blocks of the project: name -> settings
/// text, several per name (one per target and the project).
List<(String, String)> _configurations(String project) => [
  for (final m in RegExp(
    r'isa = XCBuildConfiguration;(.*?)\n\t\t\tname = "?([\w-]+)"?;',
    dotAll: true,
  ).allMatches(project))
    (m.group(2)!, m.group(1)!),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const dev = golpoDevHosts;

  test(
    'the build under test (${dev ? 'GOLPO_DEV_HOSTS=true' : 'no define'})',
    () {
      expect(golpoDevHosts, const bool.fromEnvironment('GOLPO_DEV_HOSTS'));
    },
  );

  group('the iOS engine', () {
    final calls = <MethodCall>[];
    late StreamController<Object?> platform;

    setUp(() {
      calls.clear();
      platform = StreamController<Object?>.broadcast(sync: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            calls.add(call);
            return null;
          });
    });

    tearDown(() async {
      await platform.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
    });

    IosTransferEngine engine(DevHostOverrides? o) => IosTransferEngine(
      paths: _paths,
      unmeteredOnly: (_) async => false,
      platformEvents: platform.stream,
      devHostOverrides: o,
    );

    Future<Map<Object?, Object?>> startWith(DevHostOverrides? o) async {
      final e = engine(o);
      await e.start(_request());
      await e.close();
      return calls.single.arguments as Map<Object?, Object?>;
    }

    test(
      'sends the development names and 127.0.0.1 '
      '${dev ? 'in this development build' : 'never in this build'}',
      () async {
        final args = await startWith(
          const DevHostOverrides(address: '127.0.0.1'),
        );
        expect(args['url'], 'https://$_store/files/c1.mp3');
        if (dev) {
          expect(args[devHostNamesKey], [_store]);
          expect(args[devHostAddressKey], '127.0.0.1');
        } else {
          expect(args.containsKey(devHostNamesKey), isFalse);
          expect(args.containsKey(devHostAddressKey), isFalse);
        }
      },
    );

    test(
      'fixtures mode adds the recorded hosts, only with the define',
      () async {
        final args = await startWith(
          const DevHostOverrides(address: '127.0.0.1', fixtures: true),
        );
        if (dev) {
          expect(args[devHostNamesKey], [
            'archive.org',
            'dn720001.ca.archive.org',
            'librivox.org',
            _store,
          ]);
        } else {
          expect(args.containsKey(devHostNamesKey), isFalse);
        }
      },
    );

    test('no valid configured address: nothing is sent', () async {
      final args = await startWith(const DevHostOverrides(address: '8.8.8.8'));
      expect(args.containsKey(devHostNamesKey), isFalse);
      expect(args.containsKey(devHostAddressKey), isFalse);
    });

    test('without overrides (the production engine) nothing is sent in this '
        'test run', () async {
      final args = await startWith(null);
      expect(args.containsKey(devHostNamesKey), isFalse);
      expect(args.containsKey(devHostAddressKey), isFalse);
    });

    test('the port rule is unchanged: a link to 8443 never reaches the '
        'platform', () async {
      final e = engine(const DevHostOverrides(address: '127.0.0.1'));
      final events = <TransferEvent>[];
      e.events.listen(events.add);
      await e.start(_request(url: 'https://$_store:8443/files/c1.mp3'));
      await Future<void>.delayed(Duration.zero);
      await e.close();
      expect(calls, isEmpty);
      expect(
        events.whereType<TransferFailed>().single.kind,
        TransferFailureKind.unsafeLink,
      );
    });
  });

  group('release and profile compiles contain none of it (by source)', () {
    const downloads = 'app/ios/Runner/Downloads';

    test('the marker is the host package\'s', () {
      expect(
        _read('packages/golpo_plugin_host/lib/src/services/dev_hosts.dart'),
        contains("devHostsMarker = '$_marker'"),
      );
    });

    test('DevHostExemption.swift is one #if DEBUG block whose #else part '
        'makes no exemption', () {
      final source = _read('$downloads/DevHostExemption.swift');
      final lines = source.trimRight().split('\n');
      expect(lines.first, '#if DEBUG');
      expect(lines.last, '#endif');
      final directives = [
        for (final l in lines)
          if (l.trimLeft().startsWith('#')) l.trim(),
      ];
      expect(directives, ['#if DEBUG', '#else', '#endif']);
      final release = source.substring(source.indexOf('\n#else\n'));
      expect(release, isNot(contains(_marker)));
      expect(release, isNot(contains('DevHostExemption')));
      expect(release, isNot(contains('devHosts')));
      expect(
        release,
        contains('var addressExemption: AddressExemption? { nil }'),
      );
      expect(
        RegExp('addressExemption: AddressExemption\\? \\{ nil \\}')
            .allMatches(release),
        hasLength(2),
      );
      final debug = source.substring(0, source.indexOf('\n#else\n'));
      expect(debug, contains('let devHostsMarker = "$_marker"'));
      expect(debug, contains('struct DevHostExemption: AddressExemption'));
    });

    test('nothing but DevHostExemption.swift implements the hook, and every '
        'other reference to the exemption is inside #if DEBUG', () {
      final dir = Directory('${_repo().path}/app/ios/Runner');
      final ref = RegExp(
        r'\bDevHostExemptions?\b|\bdevHosts\b|\bdevHostsMarker\b',
      );
      final outside = <String>[];
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.swift')) continue;
        final rel = f.path.substring(dir.path.length + 1);
        final source = f.readAsStringSync();
        expect(
          RegExp(
                r'^\s*(struct|class|enum|actor|extension)\s+\w+[^{:]*:[^{]*'
                r'\bAddressExemption\b',
                multiLine: true,
              ).hasMatch(source) &&
              !rel.endsWith('DevHostExemption.swift'),
          isFalse,
          reason: '$rel conforms to AddressExemption',
        );
        final debugOnly = _debugOnly(source);
        final lines = source.split('\n');
        for (var i = 0; i < lines.length; i++) {
          final code = lines[i].split('//').first;
          if (ref.hasMatch(code) && !debugOnly[i]) {
            outside.add('$rel:${i + 1}: ${lines[i].trim()}');
          }
        }
      }
      expect(outside, isEmpty);
    });

    test('the Swift sources name no development host: the names come only '
        'from Dart', () {
      final dir = Directory('${_repo().path}/app/ios');
      final hits = [
        for (final f in dir.listSync(recursive: true).whereType<File>())
          if (!f.path.contains('/RunnerTests/') &&
              !f.path.contains('/Pods/') &&
              !f.path.contains('/ephemeral/') &&
              (f.path.endsWith('.swift') ||
                  f.path.endsWith('.plist') ||
                  f.path.endsWith('.xcconfig') ||
                  f.path.endsWith('.pbxproj')) &&
              f.readAsStringSync().contains('golpo.test'))
            f.path,
      ];
      expect(hits, isEmpty);
    });

    test('only the Runner and RunnerTests Debug configurations set the DEBUG '
        'condition', () {
      final project = _read('app/ios/Runner.xcodeproj/project.pbxproj');
      final configs = _configurations(project);
      expect(configs.map((c) => c.$1).toSet(), {
        'Debug',
        'Release',
        'Profile',
        'Debug-store',
        'Release-store',
        'Profile-store',
        'Debug-open',
        'Release-open',
      });
      var debugRunner = 0;
      for (final (fullName, settings) in configs) {
        // Debug-open and Release-store behave as Debug and Release.
        final name = fullName.split('-').first;
        final conditions = RegExp(
          r'SWIFT_ACTIVE_COMPILATION_CONDITIONS = ([^;]*);',
        ).firstMatch(settings)?.group(1);
        if (name == 'Debug') {
          if (settings.contains('INFOPLIST_FILE = Runner/Info.plist;')) {
            expect(conditions, 'DEBUG');
            debugRunner++;
          }
          continue;
        }
        // Release and Profile: no DEBUG anywhere (the debug-info keys
        // aside), no Swift flags, nothing of the development hosts.
        final cleaned = settings
            .replaceAll('MTL_ENABLE_DEBUG_INFO', '')
            .replaceAll('DEBUG_INFORMATION_FORMAT', '');
        expect(cleaned, isNot(contains('DEBUG')), reason: name);
        expect(settings, isNot(contains('OTHER_SWIFT_FLAGS')), reason: name);
        expect(conditions, isNull, reason: name);
        for (final word in ['GOLPO_DEV', 'golpo.test', 'ca.pem']) {
          expect(settings, isNot(contains(word)), reason: '$name: $word');
        }
      }
      expect(debugRunner, 3, reason: 'Debug, Debug-store and Debug-open');
    });

    test('Release.xcconfig and Info.plist name neither the CA nor the '
        'names; no certificate is committed under app/ios', () {
      final release = _read('app/ios/Flutter/Release.xcconfig');
      expect(release.trim(), '#include "Generated.xcconfig"');
      final plist = _read('app/ios/Runner/Info.plist');
      for (final word in [
        'golpo.test',
        'BEGIN CERTIFICATE',
        'NSAppTransportSecurity',
        'GOLPO_DEV',
      ]) {
        expect(plist, isNot(contains(word)), reason: word);
      }
      final dir = Directory('${_repo().path}/app/ios');
      final found = [
        for (final f in dir.listSync(recursive: true).whereType<File>())
          if (!f.path.contains('/Pods/') &&
              !f.path.contains('/ephemeral/') &&
              (RegExp(r'\.(pem|crt|cer|der|key|p12)$').hasMatch(f.path) ||
                  (f.path.endsWith('.swift') &&
                      f.readAsStringSync().contains('-----BEGIN '))))
            f.path,
      ];
      expect(found, isEmpty);
    });

    test('the engine still uses the default trust only (no in-app override '
        'of the development CA on iOS)', () {
      final engine = _read('$downloads/BackgroundTransferEngine.swift');
      expect(
        engine,
        contains('completionHandler(.performDefaultHandling, nil)'),
      );
      expect(engine, isNot(contains('.useCredential')));
      expect(engine, isNot(contains('SecTrustSetAnchorCertificates')));
    });

    test('make test-ios-rules compiles the rules with and without DEBUG and '
        'checks the release binary for the marker', () {
      final run = _read('app/ios/RunnerTests/TransferRules/run.sh');
      expect(run, contains('swiftc -swift-version 5 -D DEBUG -o'));
      expect(run, contains('swiftc -swift-version 5 -O -o'));
      expect(run, contains(r'"$SRC/DevHostExemption.swift"'));
      expect(run, contains('MARKER="$_marker"'));
      expect(
        run,
        contains(r'grep -aq "$MARKER" "$OUT/transfer-rules-release"'),
      );
    });
  });

  group('tools/ci/ios-sim-trust.sh', () {
    late Directory tmp;
    late File ca;
    late File hosts;
    late Directory bin;
    late File log;
    final script = '${_repo().path}/tools/ci/ios-sim-trust.sh';

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('golpo-sim-trust-');
      ca = File('${tmp.path}/ca.pem')
        ..writeAsStringSync(
          '-----BEGIN CERTIFICATE-----\nTEST ONLY\n-----END CERTIFICATE-----\n',
        );
      hosts = File('${tmp.path}/hosts')
        ..writeAsStringSync('127.0.0.1 localhost\n');
      bin = Directory('${tmp.path}/bin')..createSync();
      log = File('${tmp.path}/calls.log')..writeAsStringSync('');
    });

    tearDown(() => tmp.deleteSync(recursive: true));

    /// A fake `xcrun` (and `sudo`) that log their arguments; [booted]
    /// says whether `simctl list devices booted` shows a device.
    void fakeTools({required bool booted}) {
      final xcrun = File('${bin.path}/xcrun')
        ..writeAsStringSync('''
#!/usr/bin/env bash
echo "xcrun \$*" >> "${log.path}"
if [[ "\$*" == "simctl list devices booted" ]]; then
  ${booted ? 'echo "    iPhone 16 (0000-TEST) (Booted)"' : 'echo "== Devices =="'}
fi
exit 0
''');
      final sudo = File('${bin.path}/sudo')
        ..writeAsStringSync(
          '#!/usr/bin/env bash\necho "sudo \$*" >> "${log.path}"\n',
        );
      for (final f in [xcrun, sudo]) {
        Process.runSync('chmod', ['+x', f.path]);
      }
    }

    Future<ProcessResult> runScript(List<String> args) => Process.run(
      'bash',
      [script, '--ca', ca.path, ...args],
      environment: {
        'GOLPO_HOSTS_FILE': hosts.path,
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
      },
    );

    List<String> hostsLineNames(String stdout) {
      final lines = stdout.split('\n');
      final i = lines.indexWhere((l) => l.startsWith('hosts line'));
      final line = lines[i + 1].trim().split('#').first.trim().split(' ');
      return line.skip(1).toList()..sort();
    }

    test('--dry-run prints the simctl and hosts commands and changes '
        'nothing', () async {
      fakeTools(booted: true);
      final caBefore = ca.readAsStringSync();
      final hostsBefore = hosts.readAsStringSync();
      final r = await runScript(['--dry-run']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final out = r.stdout as String;
      expect(out, contains('dry run: nothing is changed'));
      expect(
        out,
        contains("  xcrun simctl keychain booted add-root-cert '${ca.path}'"),
      );
      expect(out, contains('  127.0.0.1 $_store # golpo development hosts'));
      expect(out, contains('| sudo tee -a /etc/hosts'));
      expect(out, contains('$_store -> 127.0.0.1: NOT in ${hosts.path}'));
      expect(log.readAsStringSync(), isEmpty, reason: 'no tool was run');
      expect(ca.readAsStringSync(), caBefore);
      expect(hosts.readAsStringSync(), hostsBefore);
    });

    test('the names are golpo_plugin_host\'s devHostNames() (its source '
        'constants)', () async {
      final plain = await runScript(['--dry-run']);
      expect(
        hostsLineNames(plain.stdout as String),
        _devHostNames(fixtures: false),
      );
      final fixtures = await runScript(['--dry-run', '--fixtures']);
      expect(
        hostsLineNames(fixtures.stdout as String),
        _devHostNames(fixtures: true),
      );
    });

    test('reports names already mapped, and names mapped elsewhere', () async {
      hosts.writeAsStringSync('127.0.0.1 localhost $_store\n');
      final ok = await runScript(['--dry-run']);
      expect(
        ok.stdout,
        contains('$_store -> 127.0.0.1: already in ${hosts.path}'),
      );
      hosts.writeAsStringSync('10.0.0.9 $_store\n# 127.0.0.1 $_store\n');
      final other = await runScript(['--dry-run']);
      expect(other.stdout, contains("maps it to '10.0.0.9' instead"));
    });

    test('the address must be an IPv4 loopback or private literal', () async {
      for (final a in ['8.8.8.8', '::1', '127.0.0.256', '010.0.0.1', 'x']) {
        final r = await runScript(['--dry-run', '--address', a]);
        expect(r.exitCode, 2, reason: a);
      }
      final lan = await runScript(['--dry-run', '--address', '192.168.1.20']);
      expect(lan.exitCode, 0);
      expect(lan.stdout, contains('  192.168.1.20 $_store '));
    });

    test('a real run adds the CA to the booted simulator only and never runs '
        'sudo', () async {
      fakeTools(booted: true);
      hosts.writeAsStringSync('127.0.0.1 $_store\n');
      final r = await runScript([]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final calls = log.readAsStringSync().trim().split('\n');
      expect(
        calls,
        contains('xcrun simctl keychain booted add-root-cert ${ca.path}'),
      );
      expect(calls.where((c) => c.startsWith('sudo')), isEmpty);
      expect(calls.where((c) => c.contains(' boot ')), isEmpty);
      expect(hosts.readAsStringSync(), '127.0.0.1 $_store\n');
    });

    test('a real run with /etc/hosts not ready adds the CA, prints the line '
        'and fails', () async {
      fakeTools(booted: true);
      final r = await runScript([]);
      expect(r.exitCode, 7);
      expect(log.readAsStringSync(), contains('add-root-cert'));
      expect(log.readAsStringSync(), isNot(contains('sudo')));
      expect(r.stdout, contains('| sudo tee -a /etc/hosts'));
    });

    test('no booted simulator, no CA, or a key in the CA file: nothing is '
        'added', () async {
      fakeTools(booted: false);
      final none = await runScript([]);
      expect(none.exitCode, 5);
      expect(log.readAsStringSync(), isNot(contains('add-root-cert')));

      fakeTools(booted: true);
      ca.deleteSync();
      final missing = await runScript([]);
      expect(missing.exitCode, 3);
      ca.writeAsStringSync(
        '-----BEGIN CERTIFICATE-----\nA\n-----END CERTIFICATE-----\n'
        '-----BEGIN PRIVATE KEY-----\nB\n-----END PRIVATE KEY-----\n',
      );
      final keyed = await runScript([]);
      expect(keyed.exitCode, 3);
      expect(log.readAsStringSync(), isNot(contains('add-root-cert')));
    });

    test('by source: sudo only in printed text, no simulator boot, no write '
        'to the hosts file, and no build define', () {
      final source = File(script).readAsStringSync();
      for (final line in source.split('\n')) {
        final code = line.trimLeft();
        if (code.startsWith('#')) continue;
        if (code.contains('sudo')) {
          expect(code, startsWith('echo '), reason: line);
        }
        expect(code, isNot(contains('simctl boot')), reason: line);
        expect(code, isNot(contains('>> /etc/hosts')), reason: line);
        expect(code, isNot(contains('> /etc/hosts')), reason: line);
      }
      expect(source, isNot(contains('GOLPO_DEV_HOSTS')));
    });
  });
}
