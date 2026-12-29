/// The mock store for the journeys that need it, on the host: the real service
/// as a process of its own on loopback, with a throwaway CA, a freshly built
/// plugin package and a random token for its admin interface. The journey does
/// not get the token: its faults are switched by a second process, which is
/// the code of `make e2e-android` (tools/e2e-android/store-faults.mjs).
///
/// The store is trusted by a development build only, so these tests run with
/// `--dart-define=GOLPO_DEV_HOSTS=true` (tools/test.sh, "app development
/// hosts") and are skipped in the app's other tests.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoDevHosts;

import '../../integration_test/e2e/environment.dart';
import '../../integration_test/support/mock_store_access.dart';
import 'journey_on_host.dart';

const _tools = '../tools/mock-store';

/// What the store logged, one line for each request.
extension type StoreLog(List<String> lines) {
  /// How many requests begin with [request] ("POST /v1/purchases 201").
  int count(String request) =>
      lines.where((l) => l.contains(' $request')).length;
}

/// Declares the test [description]: the journey [name] passes, and [check]
/// gets its result file and what the store logged.
void mockStoreJourneyOnHost(
  String description,
  String name,
  void Function(Map<String, Object?> result, StoreLog log) check,
) => test(description, () async {
  final work = Directory.systemTemp.createTempSync('golpo-store-').absolute;
  addTearDown(() => work.deleteSync(recursive: true));
  final store = await _Store.start(work);
  final faults = store.serveFaults(name);
  final result = await journeyOnHost(name);
  final served = await (await faults).end();
  final log = store.log.join('\n');
  expect(
    result['passed'],
    isTrue,
    reason: '${result['log']}\nthe store:\n$log\nthe faults:\n$served',
  );
  expect(served.trim(), 'every fault is cleared');
  for (final text in ['${result['log']}', log, served]) {
    expect(text.contains(store.token), isFalse, reason: 'the token is shown');
  }
  check(result, StoreLog(store.log));
}, skip: golpoDevHosts ? false : 'needs --dart-define=GOLPO_DEV_HOSTS=true');

final class _Store {
  _Store._(this.token, this._work);

  final String token;
  final Directory _work;
  final log = <String>[];
  late final int _port;

  static Future<_Store> start(Directory work) async {
    for (final arguments in [
      ['$_tools/pki/gen.sh', '--out', work.path],
      ['$_tools/scripts/build-plugin.sh', '${work.path}/plugin'],
    ]) {
      final made = await Process.run('sh', arguments);
      expect(made.exitCode, 0, reason: '${made.stdout}${made.stderr}');
    }
    final random = Random.secure();
    final store = _Store._(
      base64Url.encode([for (var i = 0; i < 33; i++) random.nextInt(256)]),
      work,
    );
    final process = await Process.start(
      'node',
      ['$_tools/src/main.ts'],
      environment: {
        'MOCK_STORE_HOST': '127.0.0.1',
        'MOCK_STORE_PORT': '0',
        'MOCK_STORE_TLS_CERT': '${work.path}/server.pem',
        'MOCK_STORE_TLS_KEY': '${work.path}/server.key',
        'MOCK_STORE_PLUGIN_DIR': '${work.path}/plugin',
        'MOCK_STORE_CONTROL_TOKEN': store.token,
      },
    );
    addTearDown(() async {
      process.kill();
      await process.exitCode;
    });
    final port = Completer<int>();
    void line(String text) {
      store.log.add(text);
      final at = RegExp(r'listening on https://[^:]+:(\d+)').firstMatch(text);
      if (at != null && !port.isCompleted) port.complete(int.parse(at[1]!));
    }

    for (final stream in [process.stdout, process.stderr]) {
      stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(line);
    }
    store._port = await port.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () =>
          fail('the mock store did not start:\n${store.log.join('\n')}'),
    );
    mockStoreOnHost = MockStoreFromHost(
      port: store._port,
      caPem: File('${work.path}/ca.pem').readAsStringSync(),
    );
    return store;
  }

  /// Switches the faults that the journey [name] asks for, from the moment it
  /// has an output folder.
  Future<_Faults> serveFaults(String name) async {
    // Before the first wait: the journey moves to a folder of its own.
    final script = File('../tools/e2e-android/serve-faults.mjs').absolute.path;
    while (runningJourney?.name != name) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final process = await Process.start(
      'node',
      [script, runningJourney!.folder.path, name],
      environment: {
        'MOCK_STORE_PORT': '$_port',
        'MOCK_STORE_CA': '${_work.path}/ca.pem',
        'MOCK_STORE_CONTROL_TOKEN': token,
      },
    );
    addTearDown(process.kill);
    return _Faults(process);
  }
}

final class _Faults {
  _Faults(this._process)
    : _said = Future.wait([
        _process.stdout.transform(utf8.decoder).join(),
        _process.stderr.transform(utf8.decoder).join(),
      ]);

  final Process _process;
  final Future<List<String>> _said;

  /// Lets it clear every fault; answers what it said.
  Future<String> end() async {
    await _process.stdin.close();
    return (await _said).join();
  }
}
