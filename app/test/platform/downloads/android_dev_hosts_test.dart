// add-reference-plugins task 4.19 (design D9 points 1 and 2), the Dart and
// build-file half of the Android development hosts:
// - the Android engine's `start` map carries the development names and the
//   configured address ONLY in a build with `GOLPO_DEV_HOSTS` (this file
//   runs twice in `make check`: without the define in the app suite and
//   with it in tools/test.sh's development-hosts run);
// - by source, what keeps all of it out of release and profile builds: the
//   network security configs and the development CA resource live in the
//   debug source set and only the debug manifest names a config; the Gradle
//   step that writes the CA is registered for the debug build type only;
//   the release and profile `DevHostExemptions.kt` accept nothing and hold
//   no marker; no certificate is committed; the app reads no define itself.
// The Kotlin exemption is proved by `DevHostExemptionTest.kt` (JVM, real
// `RangeTransfer`); what a device does (DNS, TLS against the CA, WebView)
// is the emulator journey's (tasks 6.4, 6.6).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo/platform/downloads/dev_hosts_channel.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _channel = MethodChannel(androidDownloadsChannelName);
const _root = '/data/user/0/me.nafiulis.golpo/files/Downloads';
const _store = 'mock-store.golpo.test';
final _paths = DownloadPaths(_root);

TransferRequest _request() => TransferRequest(
  entryId: 'entry-1',
  ordinal: 0,
  url: Uri.parse('https://$_store/files/c1.mp3'),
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

/// Any file's bytes as text (icons are binary).
String _text(File f) => latin1.decode(f.readAsBytesSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const dev = golpoDevHosts;

  test(
    'the build under test (${dev ? 'GOLPO_DEV_HOSTS=true' : 'no define'})',
    () {
      expect(golpoDevHosts, const bool.fromEnvironment('GOLPO_DEV_HOSTS'));
    },
  );

  group('devHostStartArgs', () {
    test('the configured address and the fixed names, only with the '
        'define', () {
      final args = devHostStartArgs(
        const DevHostOverrides(address: '10.0.2.2'),
      );
      if (dev) {
        expect(args, {
          devHostNamesKey: [_store],
          devHostAddressKey: '10.0.2.2',
        });
      } else {
        expect(args, isEmpty);
      }
    });

    test('fixtures mode adds the recorded hosts, only with the define', () {
      final args = devHostStartArgs(
        const DevHostOverrides(address: '10.0.2.2', fixtures: true),
      );
      if (dev) {
        expect(args[devHostNamesKey], [
          'archive.org',
          'dn720001.ca.archive.org',
          'librivox.org',
          _store,
        ]);
      } else {
        expect(args, isEmpty);
      }
    });

    test('no valid configured address: nothing is sent', () {
      for (final address in [
        '',
        '8.8.8.8',
        'mock-store.golpo.test',
        '169.254.1.1',
        '::ffff:10.0.2.2',
      ]) {
        expect(
          devHostStartArgs(DevHostOverrides(address: address)),
          isEmpty,
          reason: address,
        );
      }
    });

    test('the build defines of this test run configure no address, so the '
        'production call sends nothing', () {
      expect(devHostStartArgs(), isEmpty);
    });
  });

  group('normalizeDevCaPem (a define carries the CA on one line)', () {
    const body =
        'MIIBszCCAVmgAwIBAgIUAAAAAAAAAAAAAAAAAAAAAAAAAAAwCgYIKoZIzj0EAwIwFDES'
        'MBAGA1UEAwwJVEVTVCBPTkxZ';
    final wrapped =
        '-----BEGIN CERTIFICATE-----\n'
        '${body.substring(0, 64)}\n${body.substring(64)}\n'
        '-----END CERTIFICATE-----\n';

    test('one line, line breaks as spaces, comes back in PEM form', () {
      expect(normalizeDevCaPem(wrapped.replaceAll('\n', ' ')), wrapped);
      expect(normalizeDevCaPem(wrapped), wrapped);
    });

    test('only certificate blocks are kept', () {
      const key = '-----BEGIN PRIVATE KEY----- AAAA -----END PRIVATE KEY----- ';
      expect(normalizeDevCaPem('$key$wrapped'), wrapped);
      expect(normalizeDevCaPem(key), isEmpty);
      expect(normalizeDevCaPem(''), isEmpty);
      expect(
        normalizeDevCaPem(
          '-----BEGIN CERTIFICATE----- <x> -----END CERTIFICATE-----',
        ),
        isEmpty,
      );
    });
  });

  group('the Android engine', () {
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

    Future<Map<Object?, Object?>> startWith(DevHostOverrides? o) async {
      final engine = AndroidTransferEngine(
        paths: _paths,
        unmeteredOnly: (_) async => false,
        askNotificationPermission: () async {},
        platformEvents: platform.stream,
        devHostOverrides: o,
      );
      await engine.start(_request());
      await engine.close();
      return calls.single.arguments as Map<Object?, Object?>;
    }

    test(
      'sends the development names '
      '${dev ? 'in this development build' : 'never in this build'}',
      () async {
        final args = await startWith(
          const DevHostOverrides(address: '10.0.2.2'),
        );
        expect(args['url'], 'https://$_store/files/c1.mp3');
        if (dev) {
          expect(args[devHostNamesKey], [_store]);
          expect(args[devHostAddressKey], '10.0.2.2');
        } else {
          expect(args.containsKey(devHostNamesKey), isFalse);
          expect(args.containsKey(devHostAddressKey), isFalse);
        }
      },
    );

    test('without overrides (the production engine) nothing is sent in this '
        'test run', () async {
      final args = await startWith(null);
      expect(args.containsKey(devHostNamesKey), isFalse);
      expect(args.containsKey(devHostAddressKey), isFalse);
    });

    test('the port rule is unchanged: a link to 8443 never reaches the '
        'platform', () async {
      final engine = AndroidTransferEngine(
        paths: _paths,
        unmeteredOnly: (_) async => false,
        askNotificationPermission: () async {},
        platformEvents: platform.stream,
        devHostOverrides: const DevHostOverrides(address: '10.0.2.2'),
      );
      final events = <TransferEvent>[];
      engine.events.listen(events.add);
      await engine.start(
        TransferRequest(
          entryId: 'entry-1',
          ordinal: 0,
          url: Uri.parse('https://$_store:8443/files/c1.mp3'),
          partFile: _paths.partFile('entry-1', 0),
          expectedBytes: 10,
          allowlist: DomainAllowlist.parse(const [_store]),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await engine.close();
      expect(calls, isEmpty);
      expect(
        events.whereType<TransferFailed>().single.kind,
        TransferFailureKind.unsafeLink,
      );
    });
  });

  group('release and profile builds contain none of it (by source)', () {
    const android = 'app/android/app';
    const kotlin = 'kotlin/me/nafiulis/golpo/downloads';

    test('only the debug manifest names a network security config', () {
      expect(
        _read('$android/src/main/AndroidManifest.xml'),
        isNot(contains('networkSecurityConfig')),
      );
      for (final t in ['release', 'profile']) {
        final f = File('${_repo().path}/$android/src/$t/AndroidManifest.xml');
        if (f.existsSync()) {
          expect(
            f.readAsStringSync(),
            isNot(contains('networkSecurityConfig')),
          );
        }
      }
      expect(
        _read('$android/src/debug/AndroidManifest.xml'),
        contains(
          r'android:networkSecurityConfig="@xml/${golpoNetworkSecurityConfig}"',
        ),
      );
    });

    test('the configs and the CA reference exist only in the debug source '
        'set', () {
      final src = Directory('${_repo().path}/$android/src');
      final hits = <String>[];
      for (final f in src.listSync(recursive: true).whereType<File>()) {
        final rel = f.path.substring(src.path.length + 1);
        // Kotlin is checked below (comments there may name the config).
        if (rel.startsWith('test/') || rel.endsWith('.kt')) continue;
        if (rel == 'debug/AndroidManifest.xml') continue;
        final text = _text(f);
        if (rel.contains('network_security_config') ||
            text.contains('golpo_dev_ca') ||
            text.contains('debug-overrides')) {
          hits.add(rel);
        }
      }
      hits.sort();
      expect(hits, [
        'debug/res/xml/network_security_config.xml',
        'debug/res/xml/network_security_config_no_dev_ca.xml',
      ]);
      final config = _read(
        '$android/src/debug/res/xml/network_security_config.xml',
      );
      expect(config, contains('<debug-overrides>'));
      expect(config, contains('<certificates src="@raw/golpo_dev_ca"/>'));
      expect(
        _read(
          '$android/src/debug/res/xml/network_security_config_no_dev_ca.xml',
        ),
        isNot(contains('trust-anchors')),
      );
    });

    test('the Gradle step writing the CA is registered for the debug build '
        'type only, from the build defines, never from a committed file', () {
      final gradle = _read('$android/build.gradle.kts');
      expect(
        RegExp(r'onVariants\(selector\(\)\.withBuildType\("debug"\)\)')
            .allMatches(gradle),
        hasLength(1),
      );
      expect(RegExp(r'onVariants\(').allMatches(gradle), hasLength(1));
      expect(gradle, contains('dartDefines["GOLPO_DEV_CA_PEM"]'));
      expect(gradle, contains('dartDefines["GOLPO_DEV_HOSTS"] == "true"'));
      expect(gradle, isNot(contains('pki/ca.pem')));
    });

    test('no certificate or key is committed under the Android project', () {
      final dir = Directory('${_repo().path}/$android/src');
      final found = [
        for (final f in dir.listSync(recursive: true).whereType<File>())
          if (RegExp(r'\.(pem|crt|cer|der|key|p12)$').hasMatch(f.path) ||
              _text(f).contains('-----BEGIN '))
            f.path,
      ];
      expect(found, isEmpty);
    });

    test('the release and profile exemptions accept nothing; the marker is '
        'only in the debug source set', () {
      final marker = RegExp(r"devHostsMarker = '([^']+)'")
          .firstMatch(
            _read('packages/golpo_plugin_host/lib/src/services/dev_hosts.dart'),
          )!
          .group(1)!;
      final debug = _read('$android/src/debug/$kotlin/DevHostExemptions.kt');
      expect(debug, contains('const val DEV_HOSTS_MARKER = "$marker"'));
      for (final t in ['release', 'profile']) {
        final stub = _read('$android/src/$t/$kotlin/DevHostExemptions.kt');
        expect(
          stub,
          contains('fun allowedIn(context: Context): Boolean = false'),
        );
        expect(
          stub,
          contains(
            'fun parse(args: Map<*, *>, allowed: Boolean): '
            'AddressExemption? = null',
          ),
        );
        expect(stub, isNot(contains(marker)));
        expect(stub, isNot(contains('DevHostExemption(')));
      }
      final src = Directory('${_repo().path}/$android/src');
      final holders = [
        for (final f in src.listSync(recursive: true).whereType<File>())
          if (_text(f).contains(marker)) f.path.substring(src.path.length + 1),
      ];
      expect(holders, ['debug/$kotlin/DevHostExemptions.kt']);
    });

    test('the app reads no define itself (only golpo_plugin_host does)', () {
      final lib = Directory('${_repo().path}/app/lib');
      final readers = [
        for (final f in lib.listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              RegExp(r'fromEnvironment\(\s*.GOLPO_DEV')
                  .hasMatch(f.readAsStringSync()))
            f.path,
      ];
      expect(readers, isEmpty);
    });

    test('only the development target builds with the define, and no '
        'store or release target depends on it', () {
      final make = _read('Makefile');
      final dev = RegExp(
        r'^build-android-dev:.*\n\t.*tools/android/build-dev\.sh',
        multiLine: true,
      );
      expect(dev.hasMatch(make), isTrue);
      for (final line in make.split('\n')) {
        if (line.startsWith('build-android-dev:') ||
            line.startsWith('.PHONY:')) {
          continue;
        }
        if (RegExp(r'^[A-Za-z0-9_.-]+:').hasMatch(line)) {
          expect(line, isNot(contains('build-android-dev')), reason: line);
        }
      }
      final script = _read('tools/android/build-dev.sh');
      expect(script, contains('build apk --debug'));
      expect(script, isNot(contains('--release')));
      expect(script, isNot(contains('--profile')));
    });
  });
}
