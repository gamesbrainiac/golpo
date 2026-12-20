import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/fake_plugin_port.dart';
import '../support/search_fakes.dart';

void main() {
  late FakeClock clock;
  late FakePluginPort port;
  late RecordingSearchLog log;
  late PluginSearchSource source;
  const plugin = SearchSource.plugin(id: 'mock', displayName: 'Mock Store');

  setUp(() {
    clock = FakeClock();
    log = RecordingSearchLog();
    port = FakePluginPort(
      clock: clock,
      handler: (_) => pageOf([testItem('a')]),
    );
    source = PluginSearchSource(
      source: plugin,
      port: port,
      clock: clock,
      log: log,
    );
  });

  Future<Object> run([String query = 'dracula', CancelToken? cancel]) async {
    final future = source
        .search(query, cancel ?? CancelToken())
        .then<Object>((r) => r, onError: (Object e) => e);
    await settle();
    clock.advance(Duration.zero);
    return future;
  }

  SourceStatus statusOf(Object outcome) =>
      (outcome as SearchSourceFailure).status;

  test('returns the rows of the page, built for this source', () async {
    port.handler = (_) => pageOf([testItem('a'), testItem('b')]);
    final results = await run() as SourceResults;
    expect(results.items.map((r) => r.itemId), ['a', 'b']);
    expect(results.items.every((r) => r.source == plugin), isTrue);
    expect(port.calls.single.pluginId, 'mock');
    expect(port.calls.single.query, 'dracula');
    expect(log.entries, isEmpty);
  });

  test('passes the cancel token to the port', () async {
    final token = CancelToken();
    final future = run('dracula', token);
    expect(port.calls.single.cancel, same(token));
    await future;
  });

  group('refusals map to the status they carry', () {
    for (final status in [
      SourceStatus.failed,
      SourceStatus.needsSignIn,
      SourceStatus.offline,
      SourceStatus.timedOut,
      SourceStatus.invalidResponse,
    ]) {
      test(status.name, () async {
        port.handler = (_) => PluginSearchRefusal(status);
        expect(statusOf(await run()), status);
      });
    }

    test('a status that is no problem shows as failed', () async {
      port.handler = (_) => const PluginSearchRefusal(SourceStatus.results);
      expect(statusOf(await run()), SourceStatus.failed);
    });

    test('a port that throws shows as failed, never throws', () async {
      port.handler = (_) => throw StateError('boom');
      final outcome = await run();
      expect(statusOf(outcome), SourceStatus.failed);
    });
  });

  group('rate limit back-off on the injected clock', () {
    PluginSearchRefusal limited([int? seconds]) => PluginSearchRefusal(
      SourceStatus.rateLimited,
      retryAfterSeconds: seconds,
    );

    test('fails fast without calling until the wait is over', () async {
      port.handler = (_) => limited(60);
      final first = await run() as SearchSourceFailure;
      expect(first.status, SourceStatus.rateLimited);
      expect(first.retryAfterSeconds, 60);
      expect(port.calls, hasLength(1));

      clock.advance(const Duration(seconds: 20));
      final second = await run() as SearchSourceFailure;
      expect(second.status, SourceStatus.rateLimited);
      expect(second.retryAfterSeconds, 40);
      expect(port.calls, hasLength(1), reason: 'no call during back-off');

      clock.advance(const Duration(seconds: 39, milliseconds: 500));
      final third = await run() as SearchSourceFailure;
      expect(third.retryAfterSeconds, 1);
      expect(port.calls, hasLength(1));

      clock.advance(const Duration(milliseconds: 500));
      port.handler = (_) => pageOf([testItem('a')]);
      expect(await run(), isA<SourceResults>());
      expect(port.calls, hasLength(2));
    });

    test('uses 60 seconds when the plugin gave no hint', () async {
      port.handler = (_) => limited();
      final first = await run() as SearchSourceFailure;
      expect(first.retryAfterSeconds, searchDefaultBackoffSeconds);
    });

    test('clamps hostile hints to 1 second and 1 hour', () async {
      port.handler = (_) => limited(0);
      expect((await run() as SearchSourceFailure).retryAfterSeconds, 1);
      clock.advance(const Duration(seconds: 1));
      port.handler = (_) => limited(999999999);
      expect(
        (await run() as SearchSourceFailure).retryAfterSeconds,
        searchMaxBackoffSeconds,
      );
    });

    test('logs the back-off without the query', () async {
      port.handler = (_) => limited(60);
      await run('secret query');
      expect(log.entries.single.counts, {'seconds': 60});
      expect(log.entries.single.toString(), isNot(contains('secret')));
    });
  });

  group('hostile and invalid results', () {
    test('caps a page at 50 and logs the overflow count', () async {
      port.handler = (_) =>
          pageOf([for (var i = 0; i < 100; i++) testItem('i$i')]);
      final results = await run() as SourceResults;
      expect(results.items, hasLength(50));
      expect(results.items.first.itemId, 'i0');
      expect(results.items.last.itemId, 'i49');
      final entry = log.entries.single;
      expect(entry.pluginId, 'mock');
      expect(entry.level, PluginSearchLogLevel.warn);
      expect(entry.message, contains('truncated'));
      expect(entry.counts, {'dropped': 50, 'limit': 50});
    });

    test('stops at the hard cap on a huge input', () async {
      final huge = [for (var i = 0; i < 100000; i++) testItem('i$i')];
      port.handler = (_) => pageOf(huge);
      final results = await run() as SourceResults;
      expect(results.items, hasLength(50));
      expect(log.entries.single.counts['dropped'], 99950);
    });

    test('collapses duplicate ids, first wins, and logs the count', () async {
      port.handler = (_) => pageOf([
        testItem('b1', title: 'First'),
        testItem('b1', title: 'Second'),
        testItem('b2'),
        testItem('b1', title: 'Third'),
      ]);
      final results = await run() as SourceResults;
      expect(results.items.map((r) => r.itemId), ['b1', 'b2']);
      expect(results.items.first.title, 'First');
      expect(log.entries.single.counts, {'duplicates': 2});
    });

    test('a wholly invalid response is an invalid-response failure', () async {
      port.handler = (_) => pageOf(const [], dropped: 7);
      expect(statusOf(await run()), SourceStatus.invalidResponse);
      final entry = log.entries.single;
      expect(entry.level, PluginSearchLogLevel.error);
      expect(entry.counts, {'dropped': 7});
    });

    test('a mixed page keeps its valid items and shows them', () async {
      port.handler = (_) => pageOf([testItem('a')], dropped: 3);
      final results = await run() as SourceResults;
      expect(results.items.map((r) => r.itemId), ['a']);
    });

    test('an empty page is empty, not an error', () async {
      port.handler = (_) => pageOf(const []);
      expect((await run() as SourceResults).items, isEmpty);
    });
  });

  test(
    'connectivity lost mid-query is offline, not a plugin failure',
    () async {
      port.handler = (_) =>
          const PluginSearchRefusal(SourceStatus.offline, reason: 'offline');
      final outcome = await run() as SearchSourceFailure;
      expect(outcome.status, SourceStatus.offline);
      expect(outcome.status, isNot(SourceStatus.failed));
    },
  );

  test('logs never carry query text or item content', () async {
    port.handler = (_) => pageOf([
      for (var i = 0; i < 60; i++)
        testItem('SECRET-ID', title: 'SECRET-TITLE$i'),
      for (var i = 0; i < 60; i++) testItem('x$i', title: 'SECRET-TITLE'),
    ]);
    await run('SECRET-QUERY');
    expect(log.entries, isNotEmpty);
    for (final e in log.entries) {
      expect(e.toString(), isNot(contains('SECRET')));
    }
  });
}
