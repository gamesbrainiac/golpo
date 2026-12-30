// Request entries (log-plugin-requests design D1 to D5): what is written for
// each way a request can end, that no secret gets in, that they are bounded
// and folded, and that they change nothing for the plugin.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _id = 'org.example.fetcher';
const _allow = ['example.org', 'api.example.org', 'cdn.example.org'];
const _key = 'tb-9f8e7d6c5b4a'; // invented; gitleaks:allow

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

final class _Offline implements ConnectivityProbe {
  @override
  Future<bool> isOnline() async => false;
}

/// Online, but the first question is answered only after [_until].
final class _FirstWaits implements ConnectivityProbe {
  _FirstWaits(this._until);

  final Future<void> _until;
  var _asked = false;

  @override
  Future<bool> isOnline() async {
    if (!_asked) {
      _asked = true;
      await _until;
    }
    return true;
  }
}

HostRequest _request(
  List<Object?> args, {
  String entryPoint = 'search',
  int callId = 7,
  HostCallCancellation? cancellation,
}) => HostRequest(
  pluginId: _id,
  callId: callId,
  entryPoint: entryPoint,
  requestId: 1,
  member: 'fetch',
  args: args,
  cancellation: cancellation ?? HostCallCancellation(),
);

void main() {
  late HttpsHarness h;
  late LibraryDatabase db;
  late InMemorySecretRegistry secrets;
  late PluginLogStore logs;
  late PluginRequestLog requests;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    h = await HttpsHarness.start();
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    secrets = InMemorySecretRegistry();
    // Its clock never moves: only a read flushes.
    logs = PluginLogStore(db, secrets: secrets, clock: FakeClock());
    requests = PluginRequestLog(logs);
    addTearDown(() async {
      await logs.dispose();
      await db.close();
      await h.close();
    });
  });

  PluginFetchService service({
    Duration deadline = fetchDeadline,
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    List<String> allow = _allow,
    ConnectivityProbe connectivity = const AlwaysOnline(),
    int maxConcurrent = fetchMaxConcurrent,
    int? resultLimitBytes = maxPluginValueBytes,
    HttpsHarness? world,
    bool logged = true,
  }) => PluginFetchService(
    pluginId: _id,
    client: (world ?? h).client(allow, timeouts: timeouts),
    appVersion: '1.0.0',
    connectivity: connectivity,
    secrets: secrets,
    requests: logged ? requests : null,
    deadline: deadline,
    maxConcurrent: maxConcurrent,
    resultLimitBytes: resultLimitBytes,
  );

  /// Every request entry, oldest first.
  Future<List<StoredPluginLog>> entries() async =>
      (await logs.query(_id, requests: true, limit: 5000)).reversed.toList();

  Future<PluginRequestInfo> only() async =>
      PluginRequestInfo.of((await entries()).single)!;

  /// What a plugin sees of a call: its value or its error, as text.
  Future<String> outcome(Future<Object?> call) async {
    try {
      final value = await call;
      return value is Map ? jsonEncode(value) : '$value';
    } on HostCallError catch (e) {
      return '$e';
    }
  }

  group('what an entry says', () {
    test('a successful request', () async {
      h.on('https://api.example.org/books', (r) {
        r.response.headers.contentType = ContentType.json;
        r.response.write('x' * 1200);
        return r.response.close();
      });
      await service().handle(
        _request(['https://api.example.org/books?q=emma']),
      );
      final entry = (await entries()).single;
      expect(entry.fromHost, isTrue);
      expect(entry.isRequest, isTrue);
      expect(entry.callId, 7);
      expect(entry.entryPoint, 'search');
      expect(entry.level, PluginLogLevel.info);
      final ms = entry.fields!['ms'];
      expect(ms, isA<int>());
      expect(entry.fields, {
        'kind': 'request',
        'v': 1,
        'purpose': 'fetch',
        'method': 'GET',
        'url': 'https://api.example.org/books?q=emma',
        'status': 200,
        'contentType': 'application/json; charset=utf-8',
        'sent': 0,
        'received': 1200,
        'ms': ms,
      });
      expect(
        entry.message,
        startsWith(
          'GET https://api.example.org/books?q=emma, status 200, '
          '1,200 bytes, ',
        ),
      );
    });

    test('a request body is counted', () async {
      h.ok('https://api.example.org/a', 'ok');
      await service().handle(
        _request([
          'https://api.example.org/a',
          {'method': 'post', 'body': 'héllo'},
        ]),
      );
      final info = await only();
      expect(info.method, 'POST');
      expect(info.sent, 6);
    });

    test('an answer with an error status failed, with a warning', () async {
      await service().handle(_request(['https://api.example.org/none']));
      final entry = (await entries()).single;
      expect(entry.level, PluginLogLevel.warn);
      final info = PluginRequestInfo.of(entry)!;
      expect(info.status, 404);
      expect(info.stage, isNull);
      expect(info.failed, isTrue);
    });

    test('each redirect hop, in order', () async {
      h
        ..redirect('https://api.example.org/a', 'https://cdn.example.org/b')
        ..ok('https://cdn.example.org/b', 'done');
      await service().handle(_request(['https://api.example.org/a']));
      final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
      expect(
        [for (final i in all) (i.hop, i.url, i.status)],
        [
          (0, 'https://api.example.org/a', 302),
          (1, 'https://cdn.example.org/b', 200),
        ],
      );
      expect((await entries()).last.message, startsWith('Redirect 1: GET '));
    });

    test('a redirect to a host that is not in the manifest', () async {
      h.redirect('https://api.example.org/a', 'https://evil.example.net/b');
      expect(
        await outcome(
          service().handle(_request(['https://api.example.org/a'])),
        ),
        contains('network/domain-not-allowed'),
      );
      final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
      expect(all, hasLength(2));
      expect(all.first.status, 302);
      expect(all.last.hop, 1);
      expect(all.last.url, 'https://evil.example.net/b');
      expect(all.last.stage, RequestStage.refused);
      expect(all.last.cause, RequestCause.hostNotInManifest);
    });

    test('a redirect loop ends with the limit', () async {
      h.redirect('https://api.example.org/a', '/a');
      await outcome(service().handle(_request(['https://api.example.org/a'])));
      final all = await entries();
      expect(all, hasLength(fetchMaxRedirects + 2));
      final last = PluginRequestInfo.of(all.last)!;
      expect(last.cause, 'too-many-redirects');
      expect(last.detail, contains('$fetchMaxRedirects redirects'));
    });

    test('entries of a sign-in call have no query values', () async {
      h.ok('https://api.example.org/token', '{}');
      await service().handle(
        _request([
          'https://api.example.org/token?state=af0ifjsldkj&grant_type=x',
        ], entryPoint: 'signIn'),
      );
      final info = await only();
      expect(info.purpose, RequestPurpose.signIn);
      expect(info.url, 'https://api.example.org/token');
      expect(info.params, 'grant_type, state');
      expect(
        jsonEncode((await entries()).single.fields),
        isNot(contains('af0i')),
      );
    });

    test('a file asked for while a link is made shows no path', () async {
      h.ok('https://cdn.example.org/dl/Sentinel77/one.mp3', 'x');
      await service().handle(
        _request([
          'https://cdn.example.org/dl/Sentinel77/one.mp3?t=Sentinel78&9=1',
          {'method': 'HEAD'},
        ], entryPoint: 'getDownload'),
      );
      final entry = (await entries()).single;
      expect(PluginRequestInfo.of(entry)!.url, 'https://cdn.example.org/….mp3');
      expect(PluginRequestInfo.of(entry)!.params, 't, 1 not shown');
      expect(
        '${entry.message}${entry.fieldsJson}',
        isNot(contains('Sentinel')),
      );
    });
  });

  group('a failed request says why', () {
    Future<PluginRequestInfo> after(
      PluginFetchService s,
      List<Object?> args, {
      required String error,
    }) async {
      expect(await outcome(s.handle(_request(args))), contains(error));
      final entry = (await entries()).last;
      expect(entry.level, PluginLogLevel.error);
      final info = PluginRequestInfo.of(entry)!;
      expect(info.failed, isTrue);
      return info;
    }

    test('a host missing from the manifest: nothing was sent', () async {
      final info = await after(service(), [
        'https://cdn.example.net/x',
      ], error: 'network/domain-not-allowed');
      expect(info.stage, RequestStage.refused);
      expect(info.stage!.nothingSent, isTrue);
      expect(info.cause, 'host-not-in-manifest');
      expect(
        info.detail,
        'cdn.example.net is missing from permissions.network. '
        'To let the plugin contact it, turn on "Allow any website" on its page',
      );
      expect(
        (await entries()).single.message,
        'GET https://cdn.example.net/x, nothing was sent. '
        'cdn.example.net is missing from permissions.network. '
        'To let the plugin contact it, turn on "Allow any website" on its page',
      );
      expect(h.resolver.lookups, isEmpty);
    });

    test('every other refused address names its own rule', () async {
      for (final (url, cause, words) in [
        ('http://example.org/', 'insecure-scheme', 'https'),
        ('https://example.org:8443/', 'port-not-allowed', '443'),
        ('https://bob:pw@example.org/', 'bad-address', 'password'),
        ('https://127.0.0.1/', 'bad-address', 'name of a website'),
        ('https://exa mple.org/', 'bad-address', 'cannot be read'),
        ('', 'insecure-scheme', 'https'),
      ]) {
        await outcome(service().handle(_request([url])));
        final info = PluginRequestInfo.of((await entries()).last)!;
        expect(info.cause, cause, reason: url);
        expect(info.detail, contains(words), reason: url);
        expect(info.url, isNot(contains('pw@')));
      }
    });

    test('a local name of a plugin with * is not a missing entry', () async {
      final info = await after(service(allow: ['*']), [
        'https://router.lan/',
      ], error: 'domain-not-allowed');
      expect(info.cause, 'bad-address');
      expect(info.detail, contains('router.lan is not the name of a public'));
    });

    test('a request that is not valid', () async {
      final info = await after(service(), [
        'https://example.org/',
        {'headerz': 1},
      ], error: 'invalid-request');
      expect(info.stage, RequestStage.refused);
      expect(info.cause, 'invalid-request');
      expect(info.detail, contains('unknown option'));
    });

    test('no connection', () async {
      final info = await after(service(connectivity: _Offline()), [
        'https://example.org/',
      ], error: 'network/offline');
      expect(info.cause, 'offline');
      expect(info.stage, RequestStage.refused);
    });

    test('the name lookup', () async {
      h.resolver.answers['api.example.org'] = () =>
          throw const SocketException('no such host');
      final info = await after(service(), [
        'https://api.example.org/',
      ], error: 'network/dns-failed');
      expect(info.stage, RequestStage.lookup);
      expect(info.detail, contains('no such host'));
    });

    test('a private address behind the name', () async {
      h.resolver.answers['api.example.org'] = () => [
        InternetAddress('192.168.1.10'),
      ];
      final info = await after(service(), [
        'https://api.example.org/',
      ], error: 'network/address-not-allowed');
      expect(info.stage, RequestStage.lookup);
      expect(info.detail, isNot(contains('192.168')));
    });

    test('the connection', () async {
      h.resolver.answers['api.example.org'] = () => [
        InternetAddress('203.0.114.9'),
      ];
      h.connector.refused.add(InternetAddress('203.0.114.9'));
      final info = await after(service(), [
        'https://api.example.org/',
      ], error: 'network/connect-failed');
      expect(info.stage, RequestStage.connect);
      expect(info.detail, contains('refused (test)'));
    });

    test('the certificate', () async {
      final s = PluginFetchService(
        pluginId: _id,
        client: h.client(_allow, trustTestCa: false),
        appVersion: '1.0.0',
        requests: requests,
      );
      final info = await after(s, [
        'https://api.example.org/',
      ], error: 'network/tls-failed');
      expect(info.stage, RequestStage.tls);
      expect(info.detail, contains('CERTIFICATE_VERIFY_FAILED'));
    });

    test('a server that accepts and never answers', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      h.on('https://api.example.org/slow', (r) => never.future);
      final info = await after(
        service(
          timeouts: const SecureHttpTimeouts(
            responseHead: Duration(milliseconds: 300),
          ),
        ),
        ['https://api.example.org/slow'],
        error: 'network/timeout',
      );
      expect(info.stage, RequestStage.waiting);
      expect(info.cause, 'timeout');
      expect(
        info.detail,
        matches(
          RegExp(
            r'^The time ran out while waiting for the answer, '
            r'after 0\.[3-9] s of it$',
          ),
        ),
      );
    });

    test('the limit of the whole request names itself', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      h.on('https://api.example.org/slow', (r) => never.future);
      final info = await after(
        service(deadline: const Duration(milliseconds: 500)),
        ['https://api.example.org/slow'],
        error: 'network/timeout',
      );
      expect(info.stage, RequestStage.waiting);
      expect(info.detail, contains('The time for a request (0.5 s) ran out'));
    });

    test('no free slot', () async {
      final busy = Completer<void>();
      final gate = Completer<void>();
      h.on('https://api.example.org/slow', (r) async {
        busy.complete();
        await gate.future;
        await r.response.close();
      });
      // The first call's time starts now, but it asks for a slot only once
      // the second call holds the only one.
      final s = service(
        maxConcurrent: 1,
        deadline: const Duration(milliseconds: 600),
        connectivity: _FirstWaits(busy.future),
      );
      final waiting = outcome(
        s.handle(_request(['https://api.example.org/waits'])),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final holding = outcome(
        s.handle(_request(['https://api.example.org/slow'])),
      );
      expect(await waiting, contains('network/timeout'));
      gate.complete();
      await holding;
      final info = PluginRequestInfo.of((await entries()).first)!;
      expect(info.url, endsWith('/waits'));
      expect(info.stage, RequestStage.queue);
      expect(info.stage!.nothingSent, isTrue);
      expect(info.detail, contains('other requests'));
    });

    test('too large, before and while reading', () async {
      h.ok('https://api.example.org/big', 'x' * 5000);
      final info = await after(service(resultLimitBytes: 1000), [
        'https://api.example.org/big',
      ], error: 'network/response-too-large');
      expect(info.stage, RequestStage.size);
      expect(info.status, 200);
    });

    test('an answer that is not JSON', () async {
      h.ok('https://api.example.org/page', '<html>');
      final info = await after(service(), [
        'https://api.example.org/page',
        {'responseType': 'json'},
      ], error: 'network/invalid-json');
      expect(info.stage, RequestStage.reading);
      expect(info.cause, 'invalid-json');
      expect(info.status, 200);
      expect(info.received, 6);
    });

    test('a call that no longer waits did not fail', () async {
      final arrived = Completer<void>();
      final never = Completer<void>();
      addTearDown(never.complete);
      h.on('https://api.example.org/slow', (r) {
        arrived.complete();
        return never.future;
      });
      final cancellation = HostCallCancellation();
      final call = outcome(
        service().handle(
          _request([
            'https://api.example.org/slow',
          ], cancellation: cancellation),
        ),
      );
      await arrived.future;
      cancellation.cancel();
      await call;
      final entry = (await entries()).single;
      expect(entry.level, PluginLogLevel.info);
      expect(PluginRequestInfo.of(entry)!.stage, RequestStage.cancelled);
      expect(PluginRequestInfo.of(entry)!.failed, isFalse);
    });
  });

  group('requests the host makes', () {
    test('a cover, and one that is not a picture', () async {
      h.ok('https://cdn.example.org/c.jpg', 'not a picture');
      final root = Directory.systemTemp.createTempSync('golpo-request-log-');
      addTearDown(() => root.deleteSync(recursive: true));
      final covers = EnrichmentCoverFetcher(
        allowlistOf: (_) async => DomainAllowlist.parse(_allow),
        storageRoot: FixedStorageRoot(root.path),
        clientFor: (a) => h.client(a.patterns),
        requests: requests,
      );
      for (final url in [
        'https://cdn.example.org/c.jpg',
        'https://cdn.example.org/none.jpg',
        'https://elsewhere.example.net/c.jpg',
      ]) {
        expect(await covers.download(_id, Uri.parse(url)), isNull);
      }
      final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
      expect({for (final i in all) i.purpose}, {RequestPurpose.cover});
      expect(
        [for (final i in all) i.cause],
        ['not-an-image', 'unexpected-status', 'host-not-in-manifest'],
      );
      expect((await entries()).first.callId, isNull);
    });

    test('a sample shows neither path nor query values', () async {
      h.ok('https://cdn.example.org/s/Sentinel77.mp3', 'sound');
      final file =
          await SampleFetcher(
            allowlistOf: (_) async => DomainAllowlist.parse(_allow),
            clientFor: (a) => h.client(a.patterns),
            requests: requests,
          ).download(
            _id,
            Uri.parse(
              'https://cdn.example.org/s/Sentinel77.mp3?token=Sentinel78',
            ),
          );
      await SampleFetcher.discard(file!);
      final entry = (await entries()).single;
      final info = PluginRequestInfo.of(entry)!;
      expect(info.purpose, RequestPurpose.sample);
      expect(info.url, 'https://cdn.example.org/….mp3');
      expect(info.params, 'token');
      expect(info.received, 5);
      expect(
        '${entry.message}${entry.fieldsJson}',
        isNot(contains('Sentinel')),
      );
    });

    test('a request that outlives its plugin leaves nothing', () async {
      final arrived = Completer<void>();
      final gate = Completer<void>();
      h.on('https://cdn.example.org/s.mp3', (r) async {
        arrived.complete();
        await gate.future;
        r.response.write('sound');
        await r.response.close();
      });
      final sample = SampleFetcher(
        allowlistOf: (_) async => DomainAllowlist.parse(_allow),
        clientFor: (a) => h.client(a.patterns),
        requests: requests,
      ).download(_id, Uri.parse('https://cdn.example.org/s.mp3'));
      await arrived.future;
      await logs.deleteForPlugin(_id);
      gate.complete();
      await SampleFetcher.discard((await sample)!);
      expect(await entries(), isEmpty);
    });
  });

  group('the sign-in sheet', () {
    Future<void> open(SignInSheetResult Function() result, String url) async {
      final manifest = parseManifestJson({
        'id': _id,
        'name': 'Mock Store',
        'version': '1.0.0',
        'author': {'name': 'Test'},
        'description': 'TEST ONLY',
        'apiVersion': '1.0',
        'capabilities': ['search', 'account'],
        'permissions': {
          'network': ['api.example.org'],
          'signIn': ['api.example.org'],
          'secureStorage': false,
        },
        'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
      });
      await outcome(
        SignInService(
          presenter: _Sheet(result),
          manifests: (_) => (manifest as ManifestParsed).manifest,
          trust: (_) => TrustLevel.firstParty,
          flavour: SignInFlavour.open,
          secrets: secrets,
          requests: requests,
        ).openSignIn(
          _request([
            {'url': url},
          ], entryPoint: 'signIn'),
        ),
      );
    }

    test(
      'a finished one names the page, never a value or the callback',
      () async {
        final callback = const SignInCallbackAddress(
          _id,
          flavour: SignInFlavour.open,
        ).url;
        await open(
          () => SignInSheetCompleted(callbackUrl: '$callback?code=Sentinel77'),
          'https://api.example.org/login?state=Sentinel78&client_id=abc',
        );
        final entry = (await entries()).single;
        final info = PluginRequestInfo.of(entry)!;
        expect(info.purpose, RequestPurpose.signIn);
        expect(info.url, 'https://api.example.org/login');
        expect(info.params, 'client_id, state');
        expect(info.failed, isFalse);
        expect(info.detail, contains('the user finished it'));
        expect(
          '${entry.message}${entry.fieldsJson}',
          isNot(contains('Sentinel')),
        );
      },
    );

    test('a closed one did not fail', () async {
      await open(SignInSheetCancelled.new, 'https://api.example.org/login');
      final info = await only();
      expect(info.stage, RequestStage.cancelled);
      expect(info.failed, isFalse);
    });

    test('a refused one names permissions.signIn', () async {
      await open(SignInSheetCancelled.new, 'https://cdn.example.org/login');
      expect(
        (await only()).detail,
        'cdn.example.org is missing from permissions.signIn',
      );
    });
  });

  group('no secrets', () {
    Future<String> stored() async => jsonEncode([
      for (final r in await db.customSelect('SELECT * FROM plugin_logs').get())
        r.data,
    ]);

    test('a key in the query, raw and encoded, and by name', () async {
      secrets.add(_id, _key);
      h.ok('https://api.example.org/a', 'ok');
      final hex = _key.codeUnits
          .map((c) => '%${c.toRadixString(16).padLeft(2, '0')}')
          .join();
      for (final q in [
        'x=$_key',
        'x=$hex',
        'x=${base64Url.encode(utf8.encode(_key))}',
        'api_key=never-registered-1',
      ]) {
        await service().handle(_request(['https://api.example.org/a?$q']));
        final info = PluginRequestInfo.of((await entries()).last)!;
        expect(info.url, contains('=[redacted]'), reason: q);
      }
      final raw = await stored();
      for (final secret in [_key, hex, 'never-registered-1', '9f8e7d']) {
        expect(raw, isNot(contains(secret)));
      }
    });

    test('a key that the cut would halve', () async {
      secrets.add(_id, _key);
      const prefix = 'https://cdn.example.net/';
      // At every place around the cut, no piece of the key remains.
      for (var at = -_key.length; at <= 2; at++) {
        final fill = 'a' * (maxRequestLogAddressChars + at - prefix.length);
        await outcome(service().handle(_request(['$prefix$fill$_key/more'])));
      }
      final raw = await stored();
      for (var i = 0; i + 4 <= _key.length; i++) {
        expect(raw, isNot(contains(_key.substring(i, i + 4))));
      }
    });

    test('a key registered only after the entry was stored', () async {
      const prefix = 'https://cdn.example.net/';
      final fill = 'a' * (maxRequestLogAddressChars - 9 - prefix.length);
      await outcome(service().handle(_request(['$prefix$fill$_key/more'])));
      expect((await entries()).single.message, contains(_key.substring(0, 8)));
      secrets.add(_id, _key);
      final entry = (await entries()).single;
      expect(
        '${entry.message}${entry.fieldsJson}',
        isNot(contains(_key.substring(0, 6))),
      );
      final exported = (await logs.export(_id)).single;
      expect(exported.message, isNot(contains(_key.substring(0, 6))));
    });

    test('a made-up address is bounded and cannot break the line', () async {
      const rtl = '\u202e';
      await outcome(
        service().handle(
          _request(['https://a.example.net/\u0000\n\u001b[31m${rtl}x\u200b']),
        ),
      );
      final entry = (await entries()).last;
      expect(PluginRequestInfo.of(entry)!.url, 'https://a.example.net/[31mx');
      // Hidden marks inside a key do not hide the key from redaction.
      secrets.add(_id, _key);
      final split = '${_key.substring(0, 6)}\u200b${_key.substring(6)}';
      await outcome(
        service().handle(_request(['https://a.example.net/$split'])),
      );
      expect(
        PluginRequestInfo.of((await entries()).last)!.url,
        'https://a.example.net/[redacted]',
      );
      await outcome(
        service().handle(
          _request(['https://u:$_key@b.example.net/${'y' * 1000000}']),
        ),
      );
      final last = (await entries()).last;
      expect(last.sizeBytes, lessThan(1000));
      expect(
        PluginRequestInfo.of(last)!.url,
        startsWith('https://b.example.net/… ('),
      );
    });

    test('the server cannot write into an entry either', () async {
      secrets.add(_id, _key);
      h
        ..redirect(
          'https://api.example.org/a',
          'https://evil.example.net/${'z' * 5000}?token=abc&v=$_key',
        )
        ..on('https://api.example.org/t', (r) {
          r.response.headers.set('content-type', 'text/plain; x="$_key"');
          return r.response.close();
        });
      await outcome(service().handle(_request(['https://api.example.org/a'])));
      await outcome(service().handle(_request(['https://api.example.org/t'])));
      expect(await stored(), isNot(contains(_key)));
      for (final e in await entries()) {
        expect(e.sizeBytes, lessThan(4000));
      }
    });

    test('a plugin cannot write an entry that looks like one', () async {
      logs.add(
        PluginLogEntry(
          pluginId: _id,
          time: DateTime.utc(2026),
          level: PluginLogLevel.info,
          message: 'GET https://example.org',
          fields: const {
            'kind': 'request',
            'purpose': 'fetch',
            'method': 'GET',
            'url': 'https://example.org',
          },
        ),
      );
      expect(await entries(), isEmpty);
      final message = (await logs.query(_id)).single;
      expect(message.isRequest, isFalse);
      expect(PluginRequestInfo.of(message), isNull);
    });
  });

  group('bounds', () {
    test('thousands of requests keep the message and 500 entries', () async {
      logs.add(
        PluginLogEntry(
          pluginId: _id,
          time: DateTime.utc(2026),
          level: PluginLogLevel.info,
          message: 'the one message',
        ),
      );
      final s = service();
      for (var i = 0; i < 3000; i++) {
        await outcome(s.handle(_request(['https://cdn.example.net/$i'])));
        // A request of a real plugin comes as an event from its isolate.
        await Future<void>(() {});
      }
      final all = await entries();
      expect(all, hasLength(maxRequestLogEntriesPerPlugin));
      // On a busy machine the last row may be the notice about dropped ones.
      final newest = all.lastWhere((e) => PluginRequestInfo.of(e) != null);
      expect(newest.message, contains('cdn.example.net/2999,'));
      final messages = await logs.query(_id, requests: false);
      expect(messages.single.message, 'the one message');
      final stats = await logs.stats(_id, requests: true);
      expect(stats.bytes, lessThanOrEqualTo(maxRequestLogBytesPerPlugin));
    });

    test('messages do not push out requests', () async {
      await outcome(service().handle(_request(['https://cdn.example.net/1'])));
      for (var i = 0; i < maxLogEntriesPerPlugin + 200; i++) {
        logs.add(
          PluginLogEntry(
            pluginId: _id,
            time: DateTime.utc(2026),
            level: PluginLogLevel.info,
            message: 'm$i',
          ),
        );
        if (i % 100 == 99) await logs.flush();
      }
      expect(await entries(), hasLength(1));
      expect(
        (await logs.stats(_id, requests: false)).entries,
        maxLogEntriesPerPlugin,
      );
    });

    test(
      'equal requests in a row are one entry, also across flushes',
      () async {
        final s = service();
        Future<void> ask(String url, int call) =>
            outcome(s.handle(_request([url], callId: call)));
        for (var i = 0; i < 5; i++) {
          await ask('https://cdn.example.net/poll', i);
          if (i.isEven) await logs.flush();
        }
        var all = await entries();
        expect(all, hasLength(1));
        final info = PluginRequestInfo.of(all.single)!;
        expect(info.count, 5);
        expect(info.until, isNotNull);
        expect(all.single.message, endsWith('(5 times in a row)'));
        expect(all.single.callId, 0);
        // Something in between starts a new entry.
        await ask('https://cdn.example.net/other', 6);
        await ask('https://cdn.example.net/poll', 7);
        logs.add(
          PluginLogEntry(
            pluginId: _id,
            time: DateTime.utc(2026),
            level: PluginLogLevel.info,
            message: 'waiting',
          ),
        );
        await ask('https://cdn.example.net/poll', 8);
        all = await entries();
        expect(
          [for (final e in all) PluginRequestInfo.of(e)!.count],
          [5, 1, 1, 1],
        );
      },
    );

    test('a cleared log starts a new entry', () async {
      final s = service();
      await outcome(s.handle(_request(['https://cdn.example.net/a'])));
      await logs.clear(_id);
      await outcome(s.handle(_request(['https://cdn.example.net/a'])));
      expect((await only()).count, 1);
    });
  });

  group('logging changes nothing', () {
    test('results and errors are the same with and without a log', () async {
      h
        ..ok('https://api.example.org/ok', 'fine')
        ..redirect('https://api.example.org/r', 'https://evil.example.net/')
        ..ok('https://api.example.org/page', '<html>');
      for (final args in <List<Object?>>[
        ['https://api.example.org/ok'],
        ['https://api.example.org/missing'],
        ['https://api.example.org/r'],
        [
          'https://api.example.org/page',
          {'responseType': 'json'},
        ],
        ['https://cdn.example.net/'],
        ['http://example.org/'],
        [42],
        <Object?>[],
      ]) {
        String plain(String s) => s.replaceAll(RegExp('"date":"[^"]*"'), '');
        final with_ = await outcome(service().handle(_request(args)));
        final without = await outcome(
          service(logged: false).handle(_request(args)),
        );
        expect(plain(with_), plain(without), reason: '$args');
      }
    });

    test(
      'no redaction or storage happens before the plugin has its answer',
      () {
        // The part a request waits for only notes what happened. A registry
        // that fails when asked proves nothing is redacted there.
        final store = PluginLogStore(
          db,
          secrets: _NoReads(),
          clock: FakeClock(),
        );
        final trace = PluginRequestLog(store).begin(
          pluginId: _id,
          purpose: RequestPurpose.fetch,
          url: 'https://api.example.org/${'x' * 8000}',
        );
        final before = _NoReads.asked;
        trace.answered();
        expect(store.bufferedEntries, 1);
        expect(_NoReads.asked, before);
      },
    );

    test('a stuck database delays no request and loses only entries', () async {
      final gate = Completer<void>();
      final stuck = db.transaction(() => gate.future);
      final s = service();
      for (var i = 0; i < 700; i++) {
        await outcome(s.handle(_request(['https://cdn.example.net/$i'])));
      }
      expect(logs.bufferedEntries, lessThanOrEqualTo(maxBufferedLogEntries));
      gate.complete();
      await stuck;
      final all = await entries();
      expect(all.length, lessThanOrEqualTo(maxRequestLogEntriesPerPlugin));
      expect(all.last.message, contains('were dropped before storage'));
    });
  });
}

final class _Sheet implements SignInPresenter {
  _Sheet(this._result);

  final SignInSheetResult Function() _result;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => _result();

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.continueToSignIn;
}

final class _NoReads implements SecretRegistry {
  static int asked = 0;
  final _inner = InMemorySecretRegistry();

  @override
  SecretMatcher matcherFor(String pluginId) {
    asked++;
    return _inner.matcherFor(pluginId);
  }

  @override
  void add(String pluginId, String value) => _inner.add(pluginId, value);
  @override
  void addBytes(String pluginId, List<int> bytes) =>
      _inner.addBytes(pluginId, bytes);
  @override
  void remove(String pluginId, String value) => _inner.remove(pluginId, value);
  @override
  void removeBytes(String pluginId, List<int> bytes) =>
      _inner.removeBytes(pluginId, bytes);
  @override
  void clearPlugin(String pluginId) => _inner.clearPlugin(pluginId);
}
