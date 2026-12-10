// The replay fixtures of the conformance fixture plugin (task REF-114 of
// add-reference-plugins). The plugin SDK's conformance suite runs the plugin
// of `test/fixtures/conformance/` offline; its `host.fetch` is answered by
// `tools/plugin-fixtures/conformance/fixtures/mock-store.json`. This test
// records that file from the REAL mock store (`test/support/mock_store.dart`)
// through the app's real `PluginFetchService` and secure client, so the
// fixtures are what the store and the app's fetch answer, never typed by hand,
// and fails when the committed file differs from a fresh recording. If it
// fails after a change to the store or the plugin, rewrite the file with
//
//   GOLPO_WRITE_CONFORMANCE_FIXTURES=1 fvm dart test \
//     test/gateway/conformance_replay_test.dart
//
// and commit it. The reverse direction is caught on the SDK side: a request the
// plugin makes that no fixture answers fails `bundle.fixtures` of the suite
// (`packages/plugin_sdk/test/conformance.test.ts`).
//
// The requests below are the ones the suite's calls make (see
// `tools/plugin-fixtures/conformance/conformance.json`): the sequence of its
// account, search, source, metadata, progress and texts probes, in order. Two
// values the store makes up on every run are replaced by constants, and
// nothing else is: the access token (`conformance-token`) and every
// `expiresAt` (one hour after the SDK mock clock's start, `2026-01-01T00:00Z`).
// Responses keep only the `content-type` and `retry-after` headers; requests
// pin only the `idempotency-key` header (the token the suite confirms with).
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';
import '../support/mock_store.dart';

const _pluginId = 'test.conformance.store';
const _api = 'https://api.example.org/v1';
const _callback = 'golpo-plugin://callback/$_pluginId';
const _expiresAt = '2026-01-01T01:00:00.000Z';
const _mockClockNow = '2026-01-01T00:00:00.000Z';
const _tokenForFixtures = 'conformance-token';

/// One request of the suite's sequence.
final class _Step {
  const _Step(
    this.method,
    this.path, {
    this.body,
    this.auth = true,
    this.pin = const {},
    this.before,
  });

  final String method;

  /// Path and query after `/v1`.
  final String path;
  final Object? body;

  /// Whether the plugin sends the bearer token with this request.
  final bool auth;

  /// Request headers the fixture pins.
  final Map<String, String> pin;

  /// Scripts the store just before the request.
  final void Function(MockStore store)? before;
}

final _steps = <_Step>[
  const _Step(
    'POST',
    '/token',
    auth: false,
    body: {'code': mockStoreSignInCode, 'redirectUri': _callback},
  ),
  const _Step('GET', '/account'),
  const _Step(
    'POST',
    '/books/B002/acquire',
    body: {'method': 'credit'},
    pin: {'idempotency-key': 'conformance_token_0001'},
  ),
  const _Step(
    'POST',
    '/books/B002/acquire',
    body: {'method': 'credit'},
    pin: {'idempotency-key': 'conformance_token_0002'},
  ),
  const _Step('GET', '/search?q=mock&size=10&region=us&adult=0'),
  const _Step('GET', '/search?q=mock&size=10&region=us&adult=0&page=p2'),
  const _Step('GET', '/search?q=mock&size=10&region=us&adult=0&page=p3'),
  const _Step('GET', '/books/B001'),
  const _Step('GET', '/books/B999'),
  _Step(
    'GET',
    '/search?q=throttled&size=10&region=us&adult=0',
    before: (s) => s.limitNext('/v1/search', 7),
  ),
  _Step(
    'GET',
    '/search?q=unavailable&size=10&region=us&adult=0',
    before: (s) => s.failNext('/v1/search', 500),
  ),
  const _Step('GET', '/books/B003/download?quality=high'),
  const _Step(
    'GET',
    '/metadata?title=Dracula&author=Bram%20Stoker',
    auth: false,
  ),
  const _Step(
    'PUT',
    '/progress',
    body: {
      'entries': [
        {
          'bookId': 'B001',
          'position': 120.5,
          'finished': false,
          'updatedAt': _mockClockNow,
        },
      ],
    },
  ),
  const _Step('GET', '/progress'),
  const _Step('GET', '/progress?since=2025-12-31T00%3A00%3A00.000Z'),
  const _Step('GET', '/texts?q=a', auth: false),
  const _Step('GET', '/texts?q=a&page=p2', auth: false),
  const _Step('GET', '/texts/pg345/download?format=epub', auth: false),
  const _Step('POST', '/session/revoke'),
];

Object? _normalise(Object? v) {
  if (v is Map) {
    return {
      for (final e in v.entries)
        e.key: switch (e.key) {
          'expiresAt' => _expiresAt,
          'accessToken' => _tokenForFixtures,
          _ => _normalise(e.value),
        },
    };
  }
  if (v is List) return [for (final x in v) _normalise(x)];
  return v;
}

/// Records every step against a fresh store and returns the fixture file.
Future<String> _record() async {
  final https = await HttpsHarness.start();
  try {
    final store = MockStore(https);
    final fetch = PluginFetchService(
      pluginId: _pluginId,
      client: https.client(['api.example.org']),
      appVersion: '1.0.0',
    );
    String? token;
    final fixtures = <Map<String, Object?>>[];
    for (final step in _steps) {
      step.before?.call(store);
      final headers = <String, String>{
        'Accept': 'application/json',
        if (step.auth && token != null) 'Authorization': 'Bearer $token',
        for (final e in step.pin.entries) e.key: e.value,
        if (step.body != null) 'Content-Type': 'application/json',
      };
      final url = '$_api${step.path}';
      final response = await fetch.fetch([
        url,
        {
          'method': step.method,
          'headers': headers,
          if (step.body != null) 'body': jsonEncode(step.body),
        },
      ], HostCallCancellation());
      final text = response['body']! as String;
      Object? json;
      if (text.isNotEmpty) {
        json = jsonDecode(text);
        if (step.path == '/token') {
          token = (json as Map)['accessToken']! as String;
        }
      }
      final answered = response['headers']! as Map<Object?, Object?>;
      fixtures.add({
        'request': {
          'method': step.method,
          'url': url,
          if (step.pin.isNotEmpty) 'headers': step.pin,
          if (step.body != null) 'body': {'json': step.body},
        },
        'response': {
          'status': response['status'],
          'headers': {
            for (final h in const ['content-type', 'retry-after'])
              if (answered[h] != null) h: answered[h],
          },
          if (json != null) 'body': {'json': _normalise(json)},
        },
      });
    }
    return '${const JsonEncoder.withIndent('  ').convert({'format': 1, 'fixtures': fixtures})}\n';
  } finally {
    await https.close();
  }
}

Future<File> _committed() async {
  final barrel = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  return File.fromUri(
    barrel!.resolve(
      '../../../tools/plugin-fixtures/conformance/fixtures/mock-store.json',
    ),
  );
}

void main() {
  test('recording twice gives identical files', () async {
    expect(await _record(), await _record());
  });

  test(
    'the committed replay fixtures are what the mock store answers',
    () async {
      final generated = await _record();
      final file = await _committed();
      if (Platform.environment['GOLPO_WRITE_CONFORMANCE_FIXTURES'] == '1') {
        file.writeAsStringSync(generated);
      }
      expect(
        file.existsSync() ? file.readAsStringSync() : null,
        generated,
        reason:
            '${file.path} is stale: run GOLPO_WRITE_CONFORMANCE_FIXTURES=1 '
            'fvm dart test test/gateway/conformance_replay_test.dart '
            '(in packages/golpo_plugin_host) and commit it',
      );
    },
  );

  test(
    'the sequence covers a success and each error of the scenarios',
    () async {
      final doc = jsonDecode(await _record()) as Map<String, Object?>;
      final statuses = [
        for (final f in doc['fixtures']! as List)
          ((f as Map)['response'] as Map)['status'],
      ];
      expect(statuses, containsAll([200, 204, 404, 429, 500]));
    },
  );
}
