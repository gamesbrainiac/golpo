// The sample of a plugin that may contact any website (allow-any-host
// design D7): downloaded by the host under every rule of `host.fetch`, into
// a temporary file that is removed again.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _host = 'x7.cdn-of-the-day.net';

void main() {
  late HttpsHarness h;
  late Directory temporary;

  setUp(() async {
    h = await HttpsHarness.start();
    temporary = Directory.systemTemp.createTempSync('golpo-sample-test-');
    addTearDown(() async {
      await h.close();
      temporary.deleteSync(recursive: true);
    });
  });

  SampleFetcher fetcher({int? maxBytes, Duration? timeout}) => SampleFetcher(
    allowlistOf: (id) async =>
        id == 'a' ? DomainAllowlist.parse(['*'], allowAnyHost: true) : null,
    clientFor: (allowlist) => h.client(allowlist.patterns),
    maxBytes: maxBytes ?? SampleLimits.maxBytes,
    timeout: timeout ?? SampleLimits.timeout,
    temporary: temporary,
  );

  Future<File?> get(String url, {String plugin = 'a'}) =>
      fetcher().download(plugin, Uri.parse(url));

  void expectNothingLeft() => expect(temporary.listSync(), isEmpty);

  test('the limits', () {
    expect(SampleLimits.maxBytes, 20 * 1024 * 1024);
    expect(SampleLimits.timeout, const Duration(seconds: 60));
  });

  test(
    'a sample behind a redirect becomes a file, and discard removes it',
    () async {
      h
        ..redirect('https://api.example.org/s', 'https://$_host/s')
        ..ok('https://$_host/s', 'sound');
      final file = await get('https://api.example.org/s');
      expect(file!.readAsStringSync(), 'sound');
      expect(file.path, endsWith('.mp3'));
      await SampleFetcher.discard(file);
      expectNothingLeft();
      await SampleFetcher.discard(file);
    },
  );

  test(
    'the ending comes from the address, only when it is a known one',
    () async {
      for (final (name, ending) in [
        ('a.m4a', '.m4a'),
        ('a.OGG', '.ogg'),
        ('a.exe', '.mp3'),
        ('a', '.mp3'),
      ]) {
        h.ok('https://$_host/$name', 'sound');
        expect(
          (await get('https://$_host/$name'))!.path,
          endsWith('sample$ending'),
        );
      }
    },
  );

  test('a private address is refused, first or after a redirect', () async {
    h.resolver.answer('nas.example.net', [InternetAddress('192.168.1.1')]);
    expect(await get('https://nas.example.net/s.mp3'), isNull);
    expect(h.connector.connected, isEmpty);
    h.redirect('https://api.example.org/s', 'https://nas.example.net/s');
    expect(await get('https://api.example.org/s'), isNull);
    expect(h.connector.connected, hasLength(1));
    expect(h.requestsTo('nas.example.net'), isEmpty);
    expectNothingLeft();
  });

  test('plain HTTP, another port, a local name and an IP literal are refused '
      'unresolved', () async {
    for (final url in [
      'http://$_host/s',
      'https://$_host:8443/s',
      'https://printer/s',
      'https://nas.local/s',
      'https://93.184.215.14/s',
    ]) {
      expect(await get(url), isNull, reason: url);
    }
    expect(h.resolver.lookups, isEmpty);
  });

  test('a body over the limit, an error status, an empty body and an unknown '
      'plugin give no sample and leave no file', () async {
    h.ok('https://$_host/big', 'x' * 100);
    expect(
      await fetcher(maxBytes: 99)
          .download('a', Uri.parse('https://$_host/big')),
      isNull,
    );
    h.on('https://$_host/gone', (r) {
      r.response.statusCode = 404;
      return r.response.close();
    });
    expect(await get('https://$_host/gone'), isNull);
    h.ok('https://$_host/empty', '');
    expect(await get('https://$_host/empty'), isNull);
    expect(await get('https://$_host/big', plugin: 'b'), isNull);
    expectNothingLeft();
  });

  test(
    'cancelling and the time limit end the download without a file',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      h.on('https://$_host/slow', (r) async {
        r.response.write('x');
        await r.response.flush();
        if (!started.isCompleted) started.complete();
        await release.future;
        await r.response.close();
      });
      final cancelled = Completer<void>();
      final result = fetcher().download(
        'a',
        Uri.parse('https://$_host/slow'),
        cancelled: cancelled.future,
      );
      await started.future;
      cancelled.complete();
      expect(await result, isNull);
      expect(
        await fetcher(timeout: const Duration(milliseconds: 200))
            .download('a', Uri.parse('https://$_host/slow')),
        isNull,
      );
      release.complete();
      expectNothingLeft();
    },
  );
}
