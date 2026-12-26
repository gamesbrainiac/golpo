@TestOn('vm')
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/fake_range_server.dart';
import '../support/range_engine_rig.dart';

const _size = 2 * mib;

void main() {
  late FakeRangeServer server;
  late RangeEngineRig rig;

  setUpAll(() async => server = await FakeRangeServer.start());
  setUp(() async {
    await server.reset();
    rig = await RangeEngineRig.start(server: server);
  });

  Future<void> expectServedFile(String name, int size) async {
    expect(File(rig.partFile(name)).lengthSync(), size);
    expect(
      await RangeEngineRig.sha256OfFile(rig.partFile(name)),
      await server.sha256Of(size),
    );
  }

  group('transferRetryDelay', () {
    test('doubles from 2 s, five times, then gives up', () {
      expect(
        [for (var i = 1; i <= 6; i++) transferRetryDelay(i)],
        [
          const Duration(seconds: 2),
          const Duration(seconds: 4),
          const Duration(seconds: 8),
          const Duration(seconds: 16),
          const Duration(seconds: 32),
          null,
        ],
      );
      expect(transferRetryDelay(0), isNull);
    });

    test('a longer Retry-After wins, up to the cap', () {
      expect(
        transferRetryDelay(1, retryAfter: const Duration(seconds: 7)),
        const Duration(seconds: 7),
      );
      expect(
        transferRetryDelay(4, retryAfter: const Duration(seconds: 7)),
        const Duration(seconds: 16),
      );
      expect(
        transferRetryDelay(1, retryAfter: DownloadLimits.maxRetryAfter),
        DownloadLimits.maxRetryAfter,
      );
      expect(
        transferRetryDelay(
          1,
          retryAfter: DownloadLimits.maxRetryAfter + const Duration(seconds: 1),
        ),
        isNull,
      );
    });
  });

  group('a fresh transfer', () {
    test('a file of unknown size runs to the end of the response', () async {
      final request = rig.request(
        'unknown.bin',
        size: _size,
        expected: 0,
        maxWhenUnknown: DownloadLimits.maxUnknownSizeBytes,
      );
      final last = await rig.run(request);
      expect(last, isA<TransferCompleted>());
      expect((last as TransferCompleted).bytes, _size);
      await expectServedFile('unknown.bin', _size);
    });

    test('writes the whole file, reporting validators and progress', () async {
      final request = rig.request('fresh.bin', size: _size);
      final last = await rig.run(request);
      expect(last, isA<TransferCompleted>());
      expect((last as TransferCompleted).bytes, _size);
      await expectServedFile('fresh.bin', _size);

      final progress = rig.eventsOf(request.id).whereType<TransferProgress>();
      expect(progress.first.bytesDone, 0);
      expect(progress.first.etag, isNotNull);
      expect(progress.first.lastModified, isNotNull);
      expect(progress.last.bytesDone, _size);
      // A cadence, not an event per chunk.
      expect(progress.length, lessThan(_size ~/ (64 * 1024)));
      final done = [for (final p in progress) p.bytesDone];
      expect(done, orderedEquals([...done]..sort()));

      final log = await server.requests();
      expect(log, hasLength(1));
      expect(log.single['range'], isNull);
      expect(rig.policy.checks.single.hop, 0);
      expect(rig.clock.delays, isEmpty);
    });

    test(
      'an existing complete part file completes without a request',
      () async {
        await rig.seedPartFile('whole.bin', size: _size, length: _size);
        final last = await rig.run(rig.request('whole.bin', size: _size));
        expect(last, isA<TransferCompleted>());
        expect(await server.requests(), isEmpty);
      },
    );

    test('starting a running id is a StateError', () async {
      final request = rig.request(
        'twice.bin',
        size: _size,
        params: {'throttle': 256 * 1024},
      );
      await rig.engine.start(request);
      expect(() => rig.engine.start(request), throwsStateError);
      await rig.engine.cancel(request.id);
    });
  });

  group('resume', () {
    test('a drop mid-file resumes with Range and If-Range', () async {
      const drop = 700000;
      final request = rig.request(
        'drop.bin',
        size: _size,
        params: {'dropAfter': drop, 'times': 1},
      );
      final last = await rig.run(request);
      expect(last, isA<TransferCompleted>());
      await expectServedFile('drop.bin', _size);

      final log = await server.requests();
      expect(log, hasLength(2));
      expect(log[1]['range'], 'bytes=$drop-');
      expect(log[1]['ifRange'], startsWith('"drop.bin-'));
      expect(log[1]['status'], 206);
      expect(rig.clock.delays, [const Duration(seconds: 2)]);
      expect(rig.eventsOf(request.id).whereType<TransferRestarted>(), isEmpty);
    });

    test('a cut after every declared byte completes without a retry', () async {
      // The server declares 1000 bytes more than the file and then closes.
      final request = rig.request(
        'cut.bin',
        size: _size,
        params: {'wrongLength': 1000},
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('cut.bin', _size);
      expect(await server.requests(), hasLength(1));
      expect(rig.clock.delays, isEmpty);
    });

    test('a stored part file resumes from its length on disk', () async {
      final seeded = await rig.seedPartFile(
        'resume.bin',
        size: _size,
        length: mib,
      );
      final request = rig.request(
        'resume.bin',
        size: _size,
        offset: 12, // advisory: the part file's length wins
        etag: seeded.etag,
        lastModified: seeded.lastModified,
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('resume.bin', _size);
      final log = await server.requests();
      expect(log.single['range'], 'bytes=$mib-');
      expect(log.single['ifRange'], seeded.etag);
      expect(log.single['status'], 206);
    });

    test(
      'Last-Modified is the If-Range value when there is no strong ETag',
      () async {
        final seeded = await rig.seedPartFile(
          'lm.bin',
          size: _size,
          length: mib,
        );
        final request = rig.request(
          'lm.bin',
          size: _size,
          lastModified: seeded.lastModified,
        );
        expect(await rig.run(request), isA<TransferCompleted>());
        expect(
          (await server.requests()).single['ifRange'],
          seeded.lastModified,
        );
      },
    );

    test('a part file without validators starts from zero', () async {
      await rig.seedPartFile('novalid.bin', size: _size, length: mib);
      final request = rig.request('novalid.bin', size: _size, offset: mib);
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('novalid.bin', _size);
      expect((await server.requests()).single['range'], isNull);
      expect(rig.eventsOf(request.id).first, isA<TransferRestarted>());
    });

    test('a part file longer than declared starts from zero', () async {
      await rig.seedPartFile('long.bin', size: _size, length: _size);
      final request = rig.request('long.bin', size: mib, expected: mib);
      expect(await rig.run(request), isA<TransferCompleted>());
      expect(File(rig.partFile('long.bin')).lengthSync(), mib);
      expect(rig.eventsOf(request.id).first, isA<TransferRestarted>());
    });
  });

  group('restart from zero', () {
    test('a server ignoring Range truncates and takes the 200 body', () async {
      final seeded = await rig.seedPartFile(
        'ignore.bin',
        size: _size,
        length: mib,
      );
      final request = rig.request(
        'ignore.bin',
        size: _size,
        params: {'ignoreRange': 1},
        etag: seeded.etag,
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('ignore.bin', _size);
      final log = await server.requests();
      expect(log.single['range'], 'bytes=$mib-');
      expect(log.single['status'], 200);
      final events = rig.eventsOf(request.id);
      expect(events.first, isA<TransferRestarted>());
      expect((events[1] as TransferProgress).bytesDone, 0);
    });

    test('a changed validator answers 200 to If-Range: restart', () async {
      final seeded = await rig.seedPartFile(
        'changed.bin',
        size: _size,
        length: mib,
      );
      await server.bump('changed.bin');
      final request = rig.request(
        'changed.bin',
        size: _size,
        etag: seeded.etag,
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('changed.bin', _size);
      final events = rig.eventsOf(request.id);
      expect(events.whereType<TransferRestarted>(), hasLength(1));
      final progress = events.whereType<TransferProgress>().first;
      expect(progress.bytesDone, 0);
      expect(progress.etag, isNot(seeded.etag));
      expect((await server.requests()).single['status'], 200);
    });

    test('a 206 with a different ETag restarts with a new request', () async {
      final seeded = await rig.seedPartFile(
        'weak.bin',
        size: _size,
        length: mib,
      );
      // A weak stored ETag cannot be an If-Range value, so Last-Modified is
      // sent and honoured; the 206 then carries a different ETag.
      final request = rig.request(
        'weak.bin',
        size: _size,
        etag: 'W/"old"',
        lastModified: seeded.lastModified,
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('weak.bin', _size);
      final log = await server.requests();
      expect([for (final r in log) r['status']], [206, 200]);
      expect(log[1]['range'], isNull);
      expect(
        rig.eventsOf(request.id).whereType<TransferRestarted>(),
        hasLength(1),
      );
    });
  });

  group('overrun', () {
    test(
      'aborts at the declared size plus one byte and deletes the file',
      () async {
        final request = rig.request('much.bin', size: _size, expected: mib);
        final last = await rig.run(request);
        expect(last, isA<TransferFailed>());
        last as TransferFailed;
        expect(last.kind, TransferFailureKind.tooMuchData);
        expect(last.detail, contains('byte ${mib + 1}'));
        // A chunk that crosses the limit is refused whole, so a read that
        // arrives in one piece larger than the limit (the socket decides the
        // chunk size, and under load it can) leaves nothing appended and no
        // recorded length at all: that is within the limit, not a failure.
        expect(
          rig.files.maxLength[rig.partFile('much.bin')] ?? 0,
          lessThanOrEqualTo(mib),
        );
        expect(File(rig.partFile('much.bin')).existsSync(), isFalse);
        for (final p
            in rig.eventsOf(request.id).whereType<TransferProgress>()) {
          expect(p.bytesDone, lessThanOrEqualTo(mib));
        }
      },
    );
  });

  group('retry', () {
    test(
      'every request dropping: 5 retries with exponential backoff',
      () async {
        final request = rig.request(
          'flaky.bin',
          size: _size,
          params: {'dropAfter': 0},
        );
        final last = await rig.run(request);
        expect(last, isA<TransferFailed>());
        expect((last as TransferFailed).kind, TransferFailureKind.network);
        expect(await server.requests(), hasLength(6));
        expect(rig.clock.delays, [
          for (final s in [2, 4, 8, 16, 32]) Duration(seconds: s),
        ]);
        expect(File(rig.partFile('flaky.bin')).existsSync(), isTrue);
      },
    );

    test('progress resets the retry count', () async {
      // Each attempt delivers 300 000 more bytes, then drops: 7 drops in all,
      // more than 5, yet the file completes.
      final request = rig.request(
        'steps.bin',
        size: _size,
        params: {'dropAfter': 300000},
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      await expectServedFile('steps.bin', _size);
      expect(rig.clock.delays, everyElement(const Duration(seconds: 2)));
      expect(rig.clock.delays.length, greaterThan(5));
    });

    test('503 with Retry-After waits as told, then completes', () async {
      final request = rig.request(
        'busy.bin',
        size: mib,
        params: {'status': 503, 'retryAfter': 7, 'times': 2},
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      expect(rig.clock.delays, [
        const Duration(seconds: 7),
        const Duration(seconds: 7),
      ]);
    });

    test('429 with a Retry-After past the cap fails at once', () async {
      final request = rig.request(
        'limited.bin',
        size: mib,
        params: {'status': 429, 'retryAfter': 100000},
      );
      final last = await rig.run(request) as TransferFailed;
      expect(last.kind, TransferFailureKind.server);
      expect(rig.clock.delays, isEmpty);
      expect(await server.requests(), hasLength(1));
    });

    test('a 500 every time fails as server after 5 retries', () async {
      final request = rig.request(
        'broken.bin',
        size: mib,
        params: {'status': 500},
      );
      final last = await rig.run(request) as TransferFailed;
      expect(last.kind, TransferFailureKind.server);
      expect(await server.requests(), hasLength(6));
    });
  });

  group('permanent answers', () {
    for (final (status, kind) in [
      (401, TransferFailureKind.linkRejected),
      (403, TransferFailureKind.linkRejected),
      (410, TransferFailureKind.linkRejected),
      (404, TransferFailureKind.notFound),
      (400, TransferFailureKind.notFound),
    ]) {
      test('$status fails as ${kind.name} without retry', () async {
        final request = rig.request(
          's$status.bin',
          size: mib,
          params: {'status': status},
        );
        final last = await rig.run(request) as TransferFailed;
        expect(last.kind, kind);
        expect(rig.clock.delays, isEmpty);
        expect(await server.requests(), hasLength(1));
      });
    }
  });

  group('redirects', () {
    test('each hop is checked by the policy, then followed', () async {
      final request = rig.request('hops.bin', size: mib, params: {'hops': 2});
      expect(await rig.run(request), isA<TransferCompleted>());
      expect([for (final c in rig.policy.checks) c.hop], [0, 1, 2]);
      expect(await server.requests(), hasLength(3));
    });

    test('a refused hop fails as unsafeLink and is never requested', () async {
      rig.policy.refuseAt = 1;
      final request = rig.request(
        'refused.bin',
        size: mib,
        params: {'hops': 2},
      );
      final last = await rig.run(request) as TransferFailed;
      expect(last.kind, TransferFailureKind.unsafeLink);
      expect(await server.requests(), hasLength(1));
    });

    test('too many hops fail', () async {
      final request = rig.request('loop.bin', size: mib, params: {'hops': 50});
      final last = await rig.run(request) as TransferFailed;
      expect(last.kind, TransferFailureKind.unknown);
      expect(
        await server.requests(),
        hasLength(DownloadLimits.maxTransferRedirects + 1),
      );
    });

    test('descriptor headers stay on the file host', () async {
      final other = server.base.replace(host: 'localhost');
      final target = other.replace(
        path: '/files/away.bin',
        queryParameters: {'size': '$mib'},
      );
      final request = rig.request(
        'away.bin',
        size: mib,
        params: {'redirect': target.toString(), 'times': 1},
        headers: {'Authorization': 'Bearer secret'},
      );
      expect(await rig.run(request), isA<TransferCompleted>());
      final log = await server.requests();
      expect(log, hasLength(2));
      expect(log[0]['authorization'], 'Bearer secret');
      expect(log[1]['authorization'], isNull);
    });
  });

  group('pause and cancel', () {
    TransferRequest slow(String name) =>
        rig.request(name, size: _size, params: {'throttle': 512 * 1024});

    Future<TransferProgress> firstBytes(String id) async =>
        await rig.engine.events.firstWhere(
          (e) => e is TransferProgress && e.id == id && e.bytesDone > 0,
        ) as TransferProgress;

    test('pause stops promptly, keeps the bytes and is silent', () async {
      final request = slow('pause.bin');
      final moving = firstBytes(request.id);
      await rig.engine.start(request);
      await moving;
      await rig.engine.pause(request.id);
      final reported = rig.eventsOf(request.id);
      final last = reported.whereType<TransferProgress>().last.bytesDone;
      final onDisk = File(rig.partFile('pause.bin')).lengthSync();
      expect(onDisk, greaterThanOrEqualTo(last));
      expect(onDisk, lessThan(_size));
      expect(rig.engine.running, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(rig.eventsOf(request.id), hasLength(reported.length));

      // Resumes from the bytes on disk.
      final progress = reported.whereType<TransferProgress>().last;
      await server.reset();
      final resumed = rig.request(
        'pause.bin',
        size: _size,
        offset: onDisk,
        etag: progress.etag,
        lastModified: progress.lastModified,
      );
      expect(await rig.run(resumed), isA<TransferCompleted>());
      await expectServedFile('pause.bin', _size);
      expect((await server.requests()).single['range'], 'bytes=$onDisk-');
    });

    test('cancel stops, deletes the part file and is silent', () async {
      final request = slow('cancel.bin');
      final moving = firstBytes(request.id);
      await rig.engine.start(request);
      await moving;
      final count = rig.eventsOf(request.id).length;
      await rig.engine.cancel(request.id);
      expect(File(rig.partFile('cancel.bin')).existsSync(), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(rig.eventsOf(request.id), hasLength(count));
    });

    test('pause during a backoff wait returns at once', () async {
      rig.clock.hold = true;
      final request = rig.request(
        'wait.bin',
        size: mib,
        params: {'status': 503},
      );
      final waiting = rig.clock.scheduled.first;
      await rig.engine.start(request);
      await waiting;
      await rig.engine.pause(request.id);
      rig.clock.release();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        rig.eventsOf(request.id).where((e) => e is! TransferProgress),
        isEmpty,
      );
      expect(await server.requests(), hasLength(1));
    });

    test('unknown ids are ignored', () async {
      await rig.engine.pause('nope/0');
      await rig.engine.cancel('nope/0');
    });
  });

  group('independence and the disk', () {
    test('concurrent transfers do not affect each other', () async {
      final good = rig.request('one.bin', size: _size);
      final bad = rig.request('two.bin', size: mib, params: {'status': 404});
      final results = await Future.wait([rig.run(good), rig.run(bad)]);
      expect(results[0], isA<TransferCompleted>());
      expect((results[1] as TransferFailed).kind, TransferFailureKind.notFound);
      await expectServedFile('one.bin', _size);
    });

    test('a full disk fails as storageFull and keeps the part file', () async {
      rig.files.spaceLeft = 500000;
      final request = rig.request('full.bin', size: _size);
      final last = await rig.run(request) as TransferFailed;
      expect(last.kind, TransferFailureKind.storageFull);
      expect(File(rig.partFile('full.bin')).existsSync(), isTrue);
      expect(rig.clock.delays, isEmpty);
    });
  });
}
