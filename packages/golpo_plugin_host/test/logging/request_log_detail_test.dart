// The detailed request log (log-plugin-requests design D4): what it adds,
// what it leaves out, that no secret gets in whatever way it is split, cut or
// encoded, and that it ends by itself.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _id = 'org.example.fetcher';
const _url = 'https://api.example.org/a';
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

void main() {
  late HttpsHarness h;
  late LibraryDatabase db;
  late InMemorySecretRegistry secrets;
  late FakeClock clock;
  late PluginLogStore logs;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    h = await HttpsHarness.start();
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    secrets = InMemorySecretRegistry();
    clock = FakeClock();
    logs = PluginLogStore(db, secrets: secrets, clock: clock);
    await logs.detail.turnOn(_id);
    addTearDown(() async {
      await logs.dispose();
      await db.close();
      await h.close();
    });
  });

  /// Answers [_url] with [body].
  void serve(
    Object body, {
    String? type = 'application/json',
    Map<String, Object> headers = const {},
    String url = _url,
  }) => h.on(url, (r) {
    r.response.headers.removeAll('content-type');
    if (type != null) r.response.headers.set('content-type', type);
    headers.forEach(r.response.headers.set);
    r.response.add(body is List<int> ? body : utf8.encode('$body'));
    return r.response.close();
  });

  Future<Object?> ask({
    String url = _url,
    Map<String, Object?>? options,
    String entryPoint = 'search',
  }) async {
    try {
      return await PluginFetchService(
        pluginId: _id,
        client: h.client(const ['api.example.org', 'cdn.example.org']),
        appVersion: '1.0.0',
        secrets: secrets,
        requests: PluginRequestLog(logs),
      ).handle(
        HostRequest(
          pluginId: _id,
          callId: 7,
          entryPoint: entryPoint,
          requestId: 1,
          member: 'fetch',
          args: [url, ?options],
          cancellation: HostCallCancellation(),
        ),
      );
    } on HostCallError catch (e) {
      return e;
    }
  }

  Future<List<StoredPluginLog>> entries() async =>
      (await logs.query(_id, requests: true, limit: 5000)).reversed.toList();

  Future<PluginRequestInfo> last() async =>
      PluginRequestInfo.of((await entries()).last)!;

  /// Everything the database holds about the log.
  Future<String> stored() async {
    await logs.flush();
    return jsonEncode([
      for (final r in await db.customSelect('SELECT * FROM plugin_logs').get())
        r.data,
    ]);
  }

  /// No piece of [_key] of six characters is stored.
  Future<void> expectNoKey() async {
    final raw = await stored();
    for (var i = 0; i + 6 <= _key.length; i++) {
      expect(raw, isNot(contains(_key.substring(i, i + 6))));
    }
  }

  group('what is added', () {
    test('headers and the text of both bodies', () async {
      serve('{"found": 3}', headers: {'x-served-by': 'one'});
      await ask(
        options: {
          'method': 'POST',
          'headers': {'Content-Type': 'application/json', 'X-Page': '2'},
          'body': '{"text": "emma"}',
        },
      );
      final info = await last();
      expect(info.isDetailed, isTrue);
      String? header(Map<String, List<String>>? all, String name) => all!
          .entries
          .where((e) => e.key.toLowerCase() == name)
          .single
          .value
          .single;
      expect(header(info.requestHeaders, 'x-page'), '2');
      expect(
        header(info.requestHeaders, 'user-agent'),
        'Golpo/1.0.0 (plugin $_id)',
      );
      expect(header(info.responseHeaders, 'x-served-by'), 'one');
      expect(info.requestBody, '{"text": "emma"}');
      expect(info.responseBody, '{"found": 3}');
      expect(info.requestBodyNote, isNull);
      expect(info.responseBodyNote, isNull);
      // The one-line text stays one line.
      expect((await entries()).last.message, isNot(contains('found')));
    });

    test('the answer that could not be used is shown', () async {
      serve('<html>Sorry</html>', type: 'text/html');
      await ask(options: {'responseType': 'json'});
      final info = await last();
      expect(info.cause, 'invalid-json');
      expect(info.responseBody, '<html>Sorry</html>');
    });

    test('each hop has its own headers and only the last a body', () async {
      h.redirect(_url, 'https://cdn.example.org/b');
      serve('done', type: 'text/plain', url: 'https://cdn.example.org/b');
      await ask();
      final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
      expect(all, hasLength(2));
      expect(all.first.responseHeaders!['location'], [
        'https://cdn.example.org/b',
      ]);
      expect(all.first.responseBody, isNull);
      expect(all.last.responseBody, 'done');
    });

    test('nothing for a request that was never sent', () async {
      await ask(url: 'https://cdn.example.net/x');
      expect((await last()).isDetailed, isFalse);
    });

    test('nothing for covers and samples', () async {
      serve('sound', type: 'text/plain', url: 'https://cdn.example.org/s.mp3');
      final file = await SampleFetcher(
        allowlistOf: (_) async => DomainAllowlist.parse(['cdn.example.org']),
        clientFor: (a) => h.client(a.patterns),
        requests: PluginRequestLog(logs),
      ).download(_id, Uri.parse('https://cdn.example.org/s.mp3'));
      await SampleFetcher.discard(file!);
      expect((await last()).isDetailed, isFalse);
    });

    test('line breaks stay, other control characters go', () async {
      serve('one\n\ttwo\u202e\u001b[31m', type: 'text/plain');
      await ask();
      expect((await last()).responseBody, 'one\n\ttwo[31m');
    });
  });

  group('what is left out', () {
    Future<PluginRequestInfo> post(
      Object body, {
      String url = _url,
      String entryPoint = 'search',
      Map<String, Object?> headers = const {},
    }) async {
      await ask(
        url: url,
        entryPoint: entryPoint,
        options: {'method': 'POST', 'body': body, 'headers': headers},
      );
      return last();
    }

    test('both bodies of a sign-in, wherever it is made', () async {
      serve('{"who": "Sentinel77"}');
      for (final info in [
        await post('Sentinel78', entryPoint: 'signIn'),
        await post('grant_type=x&v=Sentinel78'),
        await post('{"code_verifier": "Sentinel78"}'),
        await post('Sentinel78', url: '$_url?grant_type=device'),
      ]) {
        expect(info.requestBody, isNull);
        expect(info.responseBody, isNull);
        expect(info.requestBodyNote, RequestBodyNote.signIn);
        expect(info.responseBodyNote, RequestBodyNote.signIn);
      }
      serve('{"access_token": "Sentinel77", "expires_in": 3600}');
      expect((await post('x=1')).requestBodyNote, RequestBodyNote.signIn);
      expect(await stored(), isNot(contains('Sentinel')));
    });

    test('both bodies when the request carries a secret in its', () async {
      secrets.add(_id, _key);
      serve('{"who": "Sentinel77"}');
      for (final body in <Object>[
        '{"v": "$_key"}',
        'v=${_key.replaceAll('-', '%2D')}',
        base64.encode(utf8.encode('user:$_key')),
        // Broken over lines, as a mail does it.
        '${_key.substring(0, 7)}\r\n${_key.substring(7)}',
        // At the end of a long one.
        '${'word ' * 5000}$_key',
        // By its name alone.
        '{"password": "never-registered"}',
        'api_key=never-registered',
        // In bytes that are no text.
        {
          'base64': base64.encode([0, 255, 0, ...utf8.encode(_key)]),
        },
      ]) {
        final info = await post(body);
        expect(info.requestBody, isNull, reason: '$body');
        expect(info.responseBody, isNull, reason: '$body');
        expect(info.requestBodyNote, isNotNull);
        expect(info.responseBodyNote, isNotNull);
      }
      expect(await stored(), isNot(contains('Sentinel77')));
      expect(await stored(), isNot(contains('never-registered')));
      await expectNoKey();
    });

    test('a request body too large to be checked', () async {
      serve('{"ok": true}');
      final info = await post('a ' * maxRequestLogRequestBodyBytes);
      expect(info.requestBodyNote, RequestBodyNote.tooLarge);
      expect(info.responseBodyNote, RequestBodyNote.tooLarge);
    });

    test('anything that is not text', () async {
      for (final (body, type) in <(List<int>, String?)>[
        (utf8.encode('plain'), 'audio/mpeg'),
        (utf8.encode('plain'), 'application/octet-stream'),
        ([1, 0, 2], 'text/plain'),
        ([0x68, 0xFF, 0xFE], 'text/plain'),
        ([0x68, 0xFF, 0xFE], null),
        (utf8.encode('plain'), 'text/plain; charset=utf-16'),
      ]) {
        serve(body, type: type);
        await ask();
        final info = await last();
        expect(info.responseBody, isNull, reason: '$type');
        expect(info.responseBodyNote, RequestBodyNote.binary, reason: '$type');
      }
    });

    test('the path and the values of a link to a file', () async {
      serve(
        r'{"mp3": "https:\/\/cdn.example.org\/dl\/Sentinel77\/1.mp3?t=Sentinel78", '
        '"plain": "https://cdn.example.org/dl/Sentinel77/1.m4b?t=Sentinel78", '
        '"page": "https://cdn.example.org/about"}',
      );
      await ask();
      final info = await last();
      expect(
        info.responseBody,
        '{"mp3": "https://cdn.example.org/….mp3", '
        '"plain": "https://cdn.example.org/….m4b", '
        '"page": "https://cdn.example.org/about"}',
      );
      // While a link is made, every link is one.
      serve(
        '{"data": "https://cdn.example.org/get/Sentinel77?v=Sentinel78", '
        '"next": "https%3A%2F%2Fcdn.example.org%2FSentinel77"}',
        headers: {'location': 'https://cdn.example.org/Sentinel77'},
      );
      await ask(entryPoint: 'getDownload');
      expect(
        (await last()).responseBody,
        '{"data": "https://cdn.example.org/…", '
        '"next": "https://cdn.example.org/…"}',
      );
      expect(await stored(), isNot(contains('Sentinel')));
    });
  });

  group('no secrets', () {
    setUp(() => secrets.add(_id, _key));

    test('in a header, by value, by name and split over several', () async {
      serve(
        'ok',
        type: 'text/plain',
        headers: {
          'x-echo': 'got $_key',
          'x-session-hint': 'Sentinel77',
          'set-cookie': 'sid=Sentinel78; Path=/',
        },
      );
      await ask(
        options: {
          'headers': {
            'Authorization': 'Bearer Sentinel79',
            'X-Plain': _key,
            'X-Passkey': 'Sentinel80',
            'X-One': _key.substring(0, 5),
            'X-Two': _key.substring(5, 10),
            'X-Three': _key.substring(10),
          },
        },
      );
      final info = await last();
      Object? sent(String name) => info.requestHeaders!.entries
          .singleWhere((e) => e.key.toLowerCase() == name)
          .value
          .single;
      expect(sent('authorization'), '[redacted]');
      expect(sent('x-plain'), '[redacted]');
      expect(sent('x-passkey'), '[redacted]');
      expect(sent('x-one'), '[redacted]');
      expect(sent('x-two'), '[redacted]');
      expect(sent('x-three'), '[redacted]');
      expect(info.responseHeaders!['x-echo'], ['got [redacted]']);
      expect(info.responseHeaders!['x-session-hint'], ['[redacted]']);
      expect(info.responseHeaders!['set-cookie'], ['sid=[redacted]; Path=/']);
      expect(await stored(), isNot(contains('Sentinel')));
      await expectNoKey();
    });

    test('in an answer, at every place around both cuts', () async {
      for (final limit in [
        maxRequestLogBodyChars,
        requestLogBodyWindowChars,
        requestLogBodyWindowBytes,
      ]) {
        for (var at = -_key.length - 1; at <= 1; at += 2) {
          serve('${'a ' * ((limit + at) ~/ 2)}$_key${' b' * 20}');
          await ask();
          expect(
            (await last()).responseBody!.length,
            lessThanOrEqualTo(maxRequestLogBodyChars),
          );
        }
      }
      await expectNoKey();
    });

    test('that move into view because others before them are hidden', () async {
      // Each long value shrinks to a marker, so what was far behind the cut
      // comes into view: the end of the window, with half a key, too.
      final long = 'q' * 400;
      final filled = List.filled(19, 'token=$long ').join();
      final gap = requestLogBodyWindowChars - filled.length - 8;
      serve('$filled${'z' * gap} $_key and more', type: 'text/plain');
      await ask();
      expect((await last()).responseBody, isNot(contains('qqqq')));
      await expectNoKey();
    });

    test('broken over the lines of an answer', () async {
      serve(
        'x ${_key.substring(0, 7)}\n${_key.substring(7)} y',
        type: 'text/plain',
      );
      await ask();
      expect((await last()).responseBodyNote, RequestBodyNote.secret);
      await expectNoKey();
    });

    test('that are learned only after the entry was stored', () async {
      const later = 'zk-1a2b3c4d5e6f'; // invented; gitleaks:allow
      serve('you sent $later', type: 'text/plain');
      await ask(options: {'method': 'POST', 'body': 'v is $later'});
      expect((await last()).requestBody, contains(later));
      secrets.add(_id, later);
      final info = await last();
      expect(info.requestBodyNote, RequestBodyNote.secret);
      expect(info.responseBodyNote, RequestBodyNote.secret);
      final exported = (await logs.export(_id)).last;
      expect(exported.fieldsJson, isNot(contains(later.substring(0, 6))));
    });
  });

  group('the switch', () {
    test('is off at first and per plugin', () async {
      expect(logs.detail.isOn('org.example.other'), isFalse);
      expect(logs.detail.isOn(_id), isTrue);
    });

    test('off applies to a request that is already running', () async {
      h.on(_url, (r) async {
        await logs.detail.turnOff(_id);
        r.response.write('late');
        await r.response.close();
      });
      await ask();
      expect((await last()).isDetailed, isFalse);
    });

    test('ends after 24 hours, also across a restart', () async {
      Future<RequestLogDetail> restarted() async {
        final again = RequestLogDetail(DriftSettingsStore(db), clock: clock);
        await again.load();
        return again;
      }

      clock.advance(const Duration(hours: 23, minutes: 59));
      expect((await restarted()).isOn(_id), isTrue);
      clock.advance(const Duration(minutes: 1));
      expect(logs.detail.isOn(_id), isFalse);
      final after = await restarted();
      expect(after.isOn(_id), isFalse);
      // It is forgotten, so it cannot come back when the clock is set back.
      final left = (await DriftSettingsStore(db).readAll()).keys;
      expect(left.where((k) => k.contains(_id)), isEmpty);
    });

    test('a time further away than a day counts as off', () async {
      await DriftSettingsStore(db).setString(
        '$requestLogDetailSettingPrefix$_id',
        clock.now().add(const Duration(days: 3)).toIso8601String(),
      );
      final again = RequestLogDetail(DriftSettingsStore(db), clock: clock);
      await again.load();
      expect(again.isOn(_id), isFalse);
    });

    test('its watcher sees it end by itself', () async {
      final seen = <bool>[];
      final sub = logs.detail.watch(_id).listen((u) => seen.add(u != null));
      await pumpEventQueue();
      clock.advance(const Duration(hours: 24));
      await pumpEventQueue();
      expect(seen, [true, false]);
      await logs.detail.turnOn(_id);
      await logs.detail.turnOff(_id);
      await pumpEventQueue();
      expect(seen, [true, false, true, false]);
      await sub.cancel();
    });

    test('goes with the plugin and stays out of backups', () async {
      expect(
        isBackupSettingExcluded('$requestLogDetailSettingPrefix$_id', 'x'),
        isTrue,
      );
      await logs.deleteForPlugin(_id);
      expect(logs.detail.isOn(_id), isFalse);
      final left = (await DriftSettingsStore(db).readAll()).keys;
      expect(left.where((k) => k.contains(_id)), isEmpty);
    });
  });

  test('detailed entries stay within the same bounds', () async {
    final headers = {for (var i = 0; i < 60; i++) 'x-h$i': '"\\' * 400};
    serve('"\\\n' * 9000, headers: headers);
    for (var i = 0; i < 40; i++) {
      await ask(
        url: '$_url?n=$i',
        options: {
          'method': 'POST',
          'headers': {for (var i = 0; i < 50; i++) 'x-r$i': '"\\' * 60},
          'body': '"\\\n' * 5000,
        },
      );
    }
    final all = await entries();
    expect(all, hasLength(greaterThan(5)));
    for (final e in all) {
      expect(PluginRequestInfo.of(e), isNotNull);
      expect(e.fieldsJson!.length, lessThanOrEqualTo(maxRequestLogFieldsChars));
    }
    final stats = await logs.stats(_id, requests: true);
    expect(stats.bytes, lessThanOrEqualTo(maxRequestLogBytesPerPlugin));
  });

  test('the plugin gets the same with the detailed log on and off', () async {
    serve('{"access_token": "x", "n": 1}');
    String plain(Object? r) => '${r is Map ? jsonEncode(r) : r}'.replaceAll(
      RegExp('"date":"[^"]*"'),
      '',
    );
    final on = plain(await ask());
    await logs.detail.turnOff(_id);
    expect(plain(await ask()), on);
  });
}
