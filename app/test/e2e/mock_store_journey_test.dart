// The gate's way into the device journey "mock-store" (see
// journey_on_host.dart): the real mock store as a process of its own on
// loopback, with a throwaway CA and a freshly built plugin package, and the
// fake audio backend. The store is trusted by a development build only, so
// this runs with `--dart-define=GOLPO_DEV_HOSTS=true` (tools/test.sh, "app
// development hosts") and is skipped in the app's other tests.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoDevHosts;

import '../../integration_test/support/mock_store_access.dart';
import 'journey_on_host.dart';

const _tools = '../tools/mock-store';

/// Starts the store in [work]; answers what it logs.
Future<List<String>> _startStore(Directory work) async {
  for (final arguments in [
    ['$_tools/pki/gen.sh', '--out', work.path],
    ['$_tools/scripts/build-plugin.sh', '${work.path}/plugin'],
  ]) {
    final made = await Process.run('sh', arguments);
    expect(made.exitCode, 0, reason: '${made.stdout}${made.stderr}');
  }
  final process = await Process.start(
    'node',
    ['$_tools/src/main.ts'],
    environment: {
      'MOCK_STORE_HOST': '127.0.0.1',
      'MOCK_STORE_PORT': '0',
      'MOCK_STORE_TLS_CERT': '${work.path}/server.pem',
      'MOCK_STORE_TLS_KEY': '${work.path}/server.key',
      'MOCK_STORE_PLUGIN_DIR': '${work.path}/plugin',
    },
  );
  addTearDown(() async {
    process.kill();
    await process.exitCode;
  });
  final log = <String>[];
  final port = Completer<int>();
  void line(String text) {
    log.add(text);
    final at = RegExp(r'listening on https://[^:]+:(\d+)').firstMatch(text);
    if (at != null && !port.isCompleted) port.complete(int.parse(at[1]!));
  }

  for (final stream in [process.stdout, process.stderr]) {
    stream.transform(utf8.decoder).transform(const LineSplitter()).listen(line);
  }
  mockStoreOnHost = MockStoreFromHost(
    port: await port.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () => fail('the mock store did not start:\n${log.join('\n')}'),
    ),
    caPem: File('${work.path}/ca.pem').readAsStringSync(),
  );
  return log;
}

void main() {
  test(
    'a plugin is installed by link and a book bought, downloaded and played',
    () async {
      final work = Directory.systemTemp.createTempSync('golpo-store-').absolute;
      addTearDown(() => work.deleteSync(recursive: true));
      final log = await _startStore(work);
      final result = await journeyOnHost('mock-store');
      expect(
        result['passed'],
        isTrue,
        reason: '${result['log']}\nthe store:\n${log.join('\n')}',
      );
      expect(result['report'], [
        'credits of the store account: 3 before, 2 after',
      ]);
      final pictures = [
        for (final name in [
          'consent',
          'account',
          'confirmation',
          'library',
          'playing',
          'balance',
        ])
          'mock-store-$name.png',
      ];
      expect(result['pictures'], unorderedEquals(pictures));
      // What the store saw: one purchase, and each file fetched once.
      Iterable<String> seen(String request) =>
          log.where((l) => l.contains(' $request'));
      expect(seen('POST /v1/purchases 201'), hasLength(1));
      expect(seen('GET /v1/downloads/'), hasLength(4));
    },
    skip: golpoDevHosts ? false : 'needs --dart-define=GOLPO_DEV_HOSTS=true',
  );
}
