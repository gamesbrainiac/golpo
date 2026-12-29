// The open edition's update check (add-open-distribution task 2.8): every
// state, the request, ETag, throttle across restarts, rate limits and
// untrusted answers, against the API fixtures in fixtures/ and a fake
// transport and clock. No test reaches the network.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo/features/updates/update_checker.dart';
import 'package:golpo_core/golpo_core.dart' show SettingsStore;

import '../../support/update_check_harness.dart';

void main() {
  late FakeReleasesTransport transport;
  late MemorySettingsStore settings;
  late FakeClock clock;

  setUp(() {
    transport = FakeReleasesTransport();
    settings = MemorySettingsStore();
    clock = FakeClock();
  });

  UpdateChecker checker({String installed = '1.4.0'}) => testChecker(
    transport: transport,
    settings: settings,
    clock: clock,
    installed: installed,
  );

  final v150 = releaseFixture('latest-v1.5.0.json');
  final v140 = releaseFixture('latest-v1.4.0.json');

  group('the request', () {
    test('is one GET of releases/latest on the API host, with only the '
        'accept and user-agent headers', () async {
      transport.then(ok(v150, etag: 'W/"abc"'));
      await checker().check();

      expect(transport.requests, hasLength(1));
      final request = transport.requests.single;
      expect(
        request.url.toString(),
        'https://api.github.com/repos/gamesbrainiac/golpo-releases'
        '/releases/latest',
      );
      expect(request.url.host, releasesApiHost);
      expect(request.headers, {
        'accept': 'application/vnd.github+json',
        'user-agent': 'Golpo',
      });
    });

    test('carries no credential, cookie or identifier', () async {
      transport.then(ok(v150, etag: '"e1"'));
      await checker().check();
      clock.advance(const Duration(days: 1));
      transport.then(status(304));
      await checker().check();

      for (final r in transport.requests) {
        expect(
          r.headers.keys.toSet().difference({
            'accept',
            'user-agent',
            'if-none-match',
          }),
          isEmpty,
        );
        expect(r.url.hasQuery, isFalse);
        expect(r.url.userInfo, isEmpty);
        expect(r.url.scheme, 'https');
      }
    });

    test('the secure request follows no redirect, caps the body and has a '
        'deadline', () {
      final request = checker().requestFor('"e1"');
      final secure = secureRequestFor(request, Completer<void>());
      expect(secure.method, 'GET');
      expect(secure.body, isNull);
      expect(secure.followRedirects, isFalse);
      expect(secure.maxResponseBytes, releaseResponseMaxBytes);
      expect(secure.cancelled, isNotNull);
      expect(secure.url, request.url.toString());
      expect(secure.headers['if-none-match'], '"e1"');
    });

    test('a repository that is not owner/name gives no checker', () {
      for (final bad in [
        '',
        'owner',
        'owner/name/x',
        'owner/../x',
        'https://github.com/a/b',
        '-owner/name',
        'own er/name',
        'owner/na me',
      ]) {
        expect(
          () => UpdateChecker(
            releasesRepo: bad,
            transport: transport,
            settings: settings,
            installedVersion: '1.4.0',
          ),
          throwsArgumentError,
          reason: bad,
        );
      }
    });
  });

  group('the test builds on the releases page (bootstrap-foundation 7.32)', () {
    test('sit in the code repository, which the check never asks', () {
      final versions = File('../tools/versions.env').readAsLinesSync();
      expect(versions, contains('RELEASES_REPO=$testReleasesRepo'));
      final job = File('../tools/ci/prerelease-job.yml').readAsStringSync();
      expect(job, contains("github.repository == 'gamesbrainiac/golpo'"));
      expect(testReleasesRepo, isNot('gamesbrainiac/golpo'));
    });

    for (final prerelease in [true, false]) {
      test('are never offered, even as an answer '
          '(prerelease: $prerelease)', () async {
        transport.then(
          okJson({
            'tag_name': 'test-71bc829d',
            'name': 'Golpo Open test build 71bc829d',
            'draft': false,
            'prerelease': prerelease,
            'body': 'This is a **test build**',
            'assets': <Object?>[],
          }),
        );
        final state = await checker(installed: '0.0.1').check(manual: true);
        expect(state, isNot(isA<UpdateAvailable>()));
        expect(await settings.getString(UpdateCheckKeys.latest), isNull);
      });
    }
  });

  group('states', () {
    test('a newer stable release is available with notes and its page', () {
      transport.then(ok(v150));
      return expectLater(
        checker().check(),
        completion(
          isA<UpdateAvailable>()
              .having((s) => s.version.name, 'version', '1.5.0')
              .having((s) => s.notes, 'notes', contains('Chapters'))
              .having(
                (s) => s.releasePage.toString(),
                'page',
                'https://github.com/gamesbrainiac/golpo-releases'
                    '/releases/tag/v1.5.0',
              ),
        ),
      );
    });

    test('the release page is built by the app, never taken from the '
        'answer', () async {
      final doc = jsonDecode(utf8.decode(v150)) as Map<String, Object?>
        ..['html_url'] = 'https://evil.example/x';
      transport.then(okJson(doc));
      final state = await checker().check() as UpdateAvailable;
      expect(state.releasePage.host, releasesPageHost);
    });

    test('the same version is up to date', () async {
      transport.then(ok(v140));
      expect(await checker().check(), isA<UpToDate>());
    });

    test('an older release is up to date', () async {
      transport.then(ok(v140));
      expect(await checker(installed: '1.5.0').check(), isA<UpToDate>());
    });

    test('an installed release candidate is offered its stable release', () {
      transport.then(ok(v150));
      return expectLater(
        checker(installed: '1.5.0-rc.2').check(),
        completion(isA<UpdateAvailable>()),
      );
    });

    test(
      'a pre-release is never offered (flag or rc tag), nor a draft',
      () async {
        final base = jsonDecode(utf8.decode(v150)) as Map<String, Object?>;
        final answers = [
          okJson({...base, 'prerelease': true}),
          okJson({...base, 'draft': true}),
          okJson({...base, 'tag_name': 'v1.6.0-rc.1'}),
          ok(releaseFixture('latest-prerelease-v1.6.0-rc.1.json')),
        ];
        for (final answer in answers) {
          transport.then(answer);
          clock.advance(const Duration(days: 1));
          expect(await checker().check(), isA<UpToDate>());
          expect(settings.values[UpdateCheckKeys.latest], isNull);
        }
      },
    );

    test('404 is no release yet and forgets an earlier release', () async {
      transport.then(ok(v150, etag: '"e1"'));
      await checker().check();
      clock.advance(const Duration(days: 1));
      transport.then(status(404));
      expect(await checker().check(), isA<NoReleaseYet>());
      expect(settings.values[UpdateCheckKeys.latest], isNull);
      expect(settings.values[UpdateCheckKeys.etag], isNull);
    });

    test('offline is its own quiet state', () async {
      transport.then(ReleasesTransportFailure.offline);
      expect(await checker().check(), isA<UpdateCheckOffline>());
    });

    test('a refused connection could not be checked', () async {
      transport.then(ReleasesTransportFailure.refused);
      expect(
        await checker().check(),
        isA<UpdateCheckFailed>().having(
          (s) => s.problem,
          'problem',
          UpdateCheckProblem.connectionRefused,
        ),
      );
    });

    test('too large a body could not be checked', () async {
      transport.then(ReleasesTransportFailure.tooLarge);
      expect(
        await checker().check(),
        isA<UpdateCheckFailed>().having(
          (s) => s.problem,
          'problem',
          UpdateCheckProblem.unreadableAnswer,
        ),
      );
    });

    test(
      'any other status, redirects included, could not be checked',
      () async {
        for (final code in [301, 302, 307, 308, 400, 401, 403, 410, 500, 503]) {
          clock.advance(const Duration(days: 1));
          transport.then(status(code, {'location': 'https://evil.example/'}));
          expect(
            await checker().check(),
            isA<UpdateCheckFailed>().having(
              (s) => s.problem,
              'problem',
              UpdateCheckProblem.unexpectedStatus,
            ),
            reason: '$code',
          );
        }
      },
    );

    test('a development version cannot compare and sends nothing', () async {
      for (final v in ['Unknown', '', '1.0.0-dev', '1.0.0+5', 'v1.0.0']) {
        expect(
          await checker(installed: v).check(manual: true),
          isA<UpdateCheckFailed>().having(
            (s) => s.problem,
            'problem',
            UpdateCheckProblem.installedVersionUnknown,
          ),
        );
      }
      expect(transport.requests, isEmpty);
    });
  });

  group('rate limits', () {
    test('403 with remaining 0 is rate limited until the reset', () async {
      final reset = clock.now.add(const Duration(minutes: 40));
      transport.then(
        status(403, {
          'x-ratelimit-remaining': '0',
          'x-ratelimit-reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
        }),
      );
      final state = await checker().check();
      expect(
        state,
        isA<UpdateCheckRateLimited>().having(
          (s) => s.retryAt,
          'retryAt',
          reset,
        ),
      );
    });

    test('429 and 403 with retry-after are rate limited', () async {
      transport.then(status(429, {'retry-after': '120'}));
      expect(
        await checker().check(),
        isA<UpdateCheckRateLimited>().having(
          (s) => s.retryAt,
          'retryAt',
          clock.now.add(const Duration(minutes: 2)),
        ),
      );
      clock.advance(const Duration(days: 1));
      transport.then(status(403, {'retry-after': '60'}));
      expect(await checker().check(), isA<UpdateCheckRateLimited>());
      clock.advance(const Duration(days: 1));
      transport.then(status(429));
      expect(
        await checker().check(),
        isA<UpdateCheckRateLimited>().having((s) => s.retryAt, 'at', isNull),
      );
    });

    test('a manual check before the reset sends nothing; after it, one '
        'request', () async {
      transport.then(status(429, {'retry-after': '600'}));
      final c = checker();
      await c.check();
      for (var i = 0; i < 5; i++) {
        expect(await c.check(manual: true), isA<UpdateCheckRateLimited>());
      }
      expect(transport.requests, hasLength(1));
      clock.advance(const Duration(minutes: 11));
      transport.then(ok(v150));
      expect(await c.check(manual: true), isA<UpdateAvailable>());
      expect(transport.requests, hasLength(2));
    });

    test('a reset far ahead, in the past or unreadable is clamped or '
        'ignored', () {
      final now = clock.now;
      expect(
        rateLimitRetryAt({'retry-after': '99999999'}, now),
        now.add(updateRateLimitMaxWait),
      );
      expect(rateLimitRetryAt({'x-ratelimit-reset': '1'}, now), now);
      for (final bad in ['', '-5', '1e9', 'soon', '99999999999', '0x10']) {
        expect(
          rateLimitRetryAt({'retry-after': bad}, now),
          isNull,
          reason: bad,
        );
      }
      expect(rateLimitRetryAt({'retry-after': 'soon'}, now), isNull);
      expect(rateLimitRetryAt(const {}, now), isNull);
    });

    test('an automatic check after a rate limit waits a full day', () async {
      transport.then(status(429, {'retry-after': '60'}));
      await checker().check();
      clock.advance(const Duration(hours: 23));
      expect(await checker().check(), isA<UpdateCheckNotDue>());
      expect(transport.requests, hasLength(1));
    });
  });

  group('ETag', () {
    test('a stored ETag goes out as If-None-Match and 304 keeps the stored '
        'release', () async {
      transport.then(ok(v150, etag: 'W/"e1"'));
      await checker().check();
      clock.advance(const Duration(days: 1));
      transport.then(status(304));
      final state = await checker().check();

      expect(transport.requests.last.headers['if-none-match'], 'W/"e1"');
      expect(
        state,
        isA<UpdateAvailable>().having((s) => s.version.name, 'v', '1.5.0'),
      );
    });

    test('304 for an installed version that caught up is up to date', () async {
      transport.then(ok(v150, etag: '"e1"'));
      await checker().check();
      clock.advance(const Duration(days: 1));
      transport.then(status(304));
      expect(await checker(installed: '1.5.0').check(), isA<UpToDate>());
    });

    test('no ETag is sent without a stored release, and a 304 then could '
        'not be checked', () async {
      settings.values[UpdateCheckKeys.etag] = '"orphan"';
      transport.then(status(304));
      expect(await checker().check(), isA<UpdateCheckFailed>());
      expect(
        transport.requests.single.headers,
        isNot(contains('if-none-match')),
      );
      expect(settings.values[UpdateCheckKeys.etag], isNull);
    });

    test('an unusable ETag is not stored', () async {
      for (final bad in ['', ' ', '"a\nb"', 'é', 'x' * 300]) {
        settings.values.clear();
        transport.then(ok(v150, etag: bad));
        await checker().check();
        expect(settings.values[UpdateCheckKeys.etag], isNull, reason: bad);
      }
    });
  });

  group('throttle', () {
    test('two starts within 24 hours make one request', () async {
      transport.then(ok(v140));
      expect(await checker().check(), isA<UpToDate>());
      clock.advance(const Duration(hours: 23, minutes: 59));
      expect(await checker().check(), isA<UpdateCheckNotDue>());
      expect(transport.requests, hasLength(1));
    });

    test('after 24 hours the next start checks again', () async {
      transport
        ..then(ok(v140))
        ..then(ok(v150));
      await checker().check();
      clock.advance(const Duration(hours: 24));
      expect(await checker().check(), isA<UpdateAvailable>());
      expect(transport.requests, hasLength(2));
    });

    test('a throttled start still shows a known newer release, without a '
        'request', () async {
      transport.then(ok(v150));
      await checker().check();
      clock.advance(const Duration(hours: 3));
      expect(await checker().check(), isA<UpdateAvailable>());
      expect(transport.requests, hasLength(1));
    });

    test('failures count as attempts: no retry storm offline', () async {
      transport.then(ReleasesTransportFailure.offline);
      for (var i = 0; i < 10; i++) {
        await checker().check();
        clock.advance(const Duration(hours: 1));
      }
      expect(transport.requests, hasLength(1));
    });

    test('a manual check skips the throttle', () async {
      transport
        ..then(ok(v140))
        ..then(ok(v140));
      await checker().check();
      clock.advance(const Duration(minutes: 5));
      expect(await checker().check(manual: true), isA<UpToDate>());
      expect(transport.requests, hasLength(2));
    });

    test('concurrent checks share one request', () async {
      transport.then(ok(v150));
      final c = checker();
      final results = await Future.wait([
        c.check(),
        c.check(manual: true),
        c.check(),
      ]);
      expect(transport.requests, hasLength(1));
      expect(results, everyElement(isA<UpdateAvailable>()));
    });

    test(
      'a stored time far in the future (clock set back) counts as due',
      () async {
        settings.values[UpdateCheckKeys.lastAttempt] =
            '${clock.now.add(const Duration(days: 30)).millisecondsSinceEpoch}';
        transport.then(ok(v140));
        await checker().check();
        expect(transport.requests, hasLength(1));
      },
    );

    test('unreadable stored values are ignored', () async {
      settings.values
        ..[UpdateCheckKeys.lastAttempt] = 'yesterday'
        ..[UpdateCheckKeys.notBefore] = '-1'
        ..[UpdateCheckKeys.latest] = '{"tag": 5}'
        ..[UpdateCheckKeys.etag] = '"e"';
      transport.then(ok(v140));
      expect(await checker().check(), isA<UpToDate>());
      expect(
        transport.requests.single.headers,
        isNot(contains('if-none-match')),
      );
    });

    test('a stored release candidate is never shown', () async {
      settings.values
        ..[UpdateCheckKeys.lastAttempt] = '${clock.now.millisecondsSinceEpoch}'
        ..[UpdateCheckKeys.latest] = '{"tag":"v9.0.0-rc.1","notes":""}';
      expect(await checker().check(), isA<UpdateCheckNotDue>());
    });

    test('when the attempt cannot be stored nothing is sent', () async {
      final broken = _FailingSettings();
      final c = UpdateChecker(
        releasesRepo: testReleasesRepo,
        transport: transport,
        settings: broken,
        installedVersion: '1.4.0',
        clock: clock.call,
      );
      expect(
        await c.check(manual: true),
        isA<UpdateCheckFailed>().having(
          (s) => s.problem,
          'problem',
          UpdateCheckProblem.storage,
        ),
      );
      expect(transport.requests, isEmpty);
    });
  });

  group('untrusted answers (fuzz table)', () {
    final base = jsonDecode(utf8.decode(v150)) as Map<String, Object?>;
    Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));
    Uint8List doc(Map<String, Object?> changes) =>
        bytes(jsonEncode({...base, ...changes}));
    Map<String, Object?> without(String key) => {...base}..remove(key);

    final cases = <String, Uint8List>{
      'empty body': Uint8List(0),
      'not JSON': bytes('<html>Unicorn</html>'),
      'truncated JSON': bytes(utf8.decode(v150).substring(0, 200)),
      'invalid UTF-8': Uint8List.fromList([0x7B, 0xFF, 0xFE, 0x7D]),
      'JSON null': bytes('null'),
      'JSON array': bytes('[${utf8.decode(v150)}]'),
      'JSON string': bytes('"v9.0.0"'),
      'JSON number': bytes('9'),
      'deep nesting': bytes('${'[' * 5000}${']' * 5000}'),
      'deep nesting inside': bytes(
        '{"tag_name":"v9.0.0","x":${'{"a":' * 3000}1${'}' * 3000}}',
      ),
      'no tag': bytes(jsonEncode(without('tag_name'))),
      'tag null': doc({'tag_name': null}),
      'tag number': doc({'tag_name': 150}),
      'tag list': doc({
        'tag_name': ['v9.0.0'],
      }),
      'tag object': doc({
        'tag_name': {'v': 'v9.0.0'},
      }),
      'tag huge': doc({'tag_name': 'v9.0.0${'0' * 100000}'}),
      'tag without v': doc({'tag_name': '9.0.0'}),
      'tag leading zero': doc({'tag_name': 'v09.0.0'}),
      'tag beta': doc({'tag_name': 'v9.0.0-beta.1'}),
      'tag build metadata': doc({'tag_name': 'v9.0.0+1'}),
      'tag spaces': doc({'tag_name': ' v9.0.0'}),
      'tag above code ceiling': doc({'tag_name': 'v2100.0.0'}),
      'tag minor 100': doc({'tag_name': 'v9.100.0'}),
      'tag rc 99': doc({'tag_name': 'v9.0.0-rc.99'}),
      'tag injection': doc({'tag_name': 'v9.0.0/../../evil'}),
      'tag Arabic digits': doc({'tag_name': 'v٩.0.0'}),
      'draft missing': bytes(jsonEncode(without('draft'))),
      'draft string': doc({'draft': 'false'}),
      'prerelease missing': bytes(jsonEncode(without('prerelease'))),
      'prerelease number': doc({'prerelease': 0}),
      'prerelease null': doc({'prerelease': null}),
      'notes number': doc({'body': 5}),
      'notes list': doc({
        'body': ['a'],
      }),
      'notes huge': doc({'body': 'x' * (releaseNotesMaxChars + 1)}),
      'body above the byte cap': doc({
        'padding': 'x' * releaseResponseMaxBytes,
      }),
    };

    for (final MapEntry(key: name, value: body) in cases.entries) {
      test('$name: could not check, no offer, no exception', () async {
        transport.then(ok(body, etag: '"e"'));
        final state = await checker().check();
        expect(
          state,
          isA<UpdateCheckFailed>().having(
            (s) => s.problem,
            'problem',
            UpdateCheckProblem.unreadableAnswer,
          ),
        );
        expect(settings.values[UpdateCheckKeys.latest], isNull);
        expect(settings.values[UpdateCheckKeys.etag], isNull);
      });
    }

    test('extra and missing optional fields are fine', () async {
      transport.then(
        okJson({
          'tag_name': 'v1.5.0',
          'draft': false,
          'prerelease': false,
          'body': null,
          'assets': 'not a list',
          'unknown': {'deep': true},
        }),
      );
      expect(
        await checker().check(),
        isA<UpdateAvailable>().having((s) => s.notes, 'notes', ''),
      );
    });

    test('random bytes never throw or offer an update', () async {
      var seed = 0x2545F491;
      int next() => seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      for (var i = 0; i < 200; i++) {
        final length = next() % 400;
        final body = Uint8List.fromList([
          for (var j = 0; j < length; j++) next() % 256,
        ]);
        clock.advance(const Duration(days: 1));
        transport.then(ok(body));
        expect(await checker().check(), isNot(isA<UpdateAvailable>()));
      }
    });

    test('random mutations of the fixture never throw', () async {
      final text = utf8.decode(v150);
      var seed = 7;
      int next() => seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      for (var i = 0; i < 200; i++) {
        final chars = text.split('');
        for (var k = 0; k < 5; k++) {
          chars[next() % chars.length] = String.fromCharCode(next() % 128);
        }
        clock.advance(const Duration(days: 1));
        transport.then(ok(bytes(chars.join())));
        final state = await checker().check();
        if (state is UpdateAvailable) {
          expect(ReleaseVersion.tryParseTag(state.version.tag), isNotNull);
        }
      }
    });
  });

  test('parseReleaseDocument reads the fixtures', () {
    expect(parseReleaseDocument(v150)?.version.name, '1.5.0');
    expect(parseReleaseDocument(v140)?.version.name, '1.4.0');
    expect(
      parseReleaseDocument(releaseFixture('latest-prerelease-v1.6.0-rc.1.json'))
          ?.ignored,
      isTrue,
    );
    expect(parseReleaseDocument(releaseFixture('not-found.json')), isNull);
    expect(parseReleaseDocument(releaseFixture('rate-limited.json')), isNull);
  });
}

/// Reads work (nothing stored); every write fails.
final class _FailingSettings implements SettingsStore {
  Never _fail() => throw StateError('disk full');

  @override
  Future<String?> getString(String key) async => null;
  @override
  Future<int?> getInt(String key) async => null;
  @override
  Future<bool?> getBool(String key) async => null;
  @override
  Future<double?> getDouble(String key) async => null;
  @override
  Future<Map<String, String>> readAll() async => const {};
  @override
  Stream<String?> watchString(String key) => Stream.value(null);
  @override
  Future<void> setString(String key, String value) async => _fail();
  @override
  Future<void> setInt(String key, int value) async => _fail();
  @override
  Future<void> setBool(String key, bool value) async => _fail();
  @override
  Future<void> setDouble(String key, double value) async => _fail();
  @override
  Future<void> remove(String key) async => _fail();
}
