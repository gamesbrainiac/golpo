@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/download_playback_rig.dart';

const _title = PluginTitle(
  pluginId: 'mock-store',
  pluginName: 'Mock Store',
  sourceId: 'dracula',
);

DownloadDescriptor _valid() => DownloadManagerRig.descriptor(sizes: [1000]);

void main() {
  late FakeDownloadSink sink;
  late FakeDownloadDescriptorPort descriptors;
  late FakeKeyWriter keys;
  late List<PluginTitle> enqueued;
  late AcquisitionEnqueuer enqueuer;

  setUp(() {
    sink = FakeDownloadSink();
    descriptors = FakeDownloadDescriptorPort.returning(_valid());
    keys = FakeKeyWriter();
    enqueued = [];
    enqueuer = AcquisitionEnqueuer(
      descriptors: descriptors,
      manager: sink,
      keys: keys,
      onEnqueued: enqueued.add,
    );
  });
  tearDown(() => enqueuer.dispose());

  Future<DownloadStartOutcome> start() =>
      enqueuer.start(_title, bookTitle: 'Dracula', authors: ['Bram Stoker']);

  group('the paths', () {
    test('a verified descriptor is enqueued with the source link', () async {
      final out = await start();
      expect(out, isA<DownloadStarted>());
      expect((out as DownloadStarted).alreadyQueued, isFalse);
      final r = sink.requests.single;
      expect(r.pluginId, 'mock-store');
      expect(r.itemId, 'dracula');
      expect(r.title, 'Dracula');
      expect(r.author, 'Bram Stoker');
      expect(jsonDecode(r.metadataJson!), {
        'sourceUrl': 'golpo://plugin/mock-store/book/dracula',
      });
      expect(enqueuer.statusOf(_title), same(out));
    });

    group('playback metadata', () {
      DownloadDescriptor withChapters(
        List<PluginChapter> chapters, {
        List<int> sizes = const [1000],
      }) {
        final base = DownloadManagerRig.descriptor(sizes: sizes);
        return DownloadDescriptor(files: base.files, chapters: chapters);
      }

      Future<Map<String, Object?>> metadata(DownloadDescriptor d) async {
        descriptors = FakeDownloadDescriptorPort.returning(d);
        enqueuer = AcquisitionEnqueuer(descriptors: descriptors, manager: sink);
        await start();
        return jsonDecode(sink.requests.last.metadataJson!)
            as Map<String, Object?>;
      }

      test('chapters with lengths become the timeline; one file gets the '
          'total', () async {
        final m = await metadata(
          withChapters(const [
            PluginChapter(title: 'One', durationSeconds: 60),
            PluginChapter(title: 'Two', durationSeconds: 90),
          ]),
        );
        expect(m['playback'], {
          'files': [
            {'durationMs': 150000},
          ],
          'chapters': [
            {'title': 'One', 'startMs': 0, 'endMs': 60000},
            {'title': 'Two', 'startMs': 60000, 'endMs': 150000},
          ],
        });
        expect(m['sourceUrl'], isNotNull);
      });

      test('one chapter per file: the chapter titles are kept as file titles '
          '(even without lengths), else none', () async {
        final one = await metadata(
          withChapters(
            const [PluginChapter(title: 'A'), PluginChapter(title: 'B')],
            sizes: const [1000, 2000],
          ),
        );
        expect(one['fileTitles'], ['A', 'B']);
        final other = await metadata(
          withChapters(
            const [PluginChapter(title: 'A')],
            sizes: const [1000, 2000],
          ),
        );
        expect(other.containsKey('fileTitles'), isFalse);
      });

      test('several files: chapters only, no file lengths guessed', () async {
        final m = await metadata(
          withChapters(
            const [PluginChapter(title: 'One', durationSeconds: 60)],
            sizes: const [1000, 2000],
          ),
        );
        expect(
          (m['playback']! as Map)['files'],
          isEmpty,
          reason: 'nothing says which file a chapter ends',
        );
        expect((m['playback']! as Map)['chapters'], hasLength(1));
      });

      test('a chapter without a length, or none at all: nothing is '
          'written', () async {
        for (final chapters in [
          const <PluginChapter>[],
          const [
            PluginChapter(title: 'One', durationSeconds: 60),
            PluginChapter(title: 'Two'),
          ],
          const [PluginChapter(title: 'Zero', durationSeconds: 0)],
          const [PluginChapter(title: '\u0000\u0001', durationSeconds: 5)],
        ]) {
          final m = await metadata(withChapters(chapters));
          expect(m.containsKey('playback'), isFalse);
        }
      });

      test('titles are sanitised and bounded again, counts are bounded', () {
        final long = 'x' * (ContractLimits.chapterTitleMaxLength + 1);
        expect(
          downloadPlaybackFromDescriptor(
            withChapters([PluginChapter(title: long, durationSeconds: 5)]),
          ),
          isNull,
        );
        expect(
          downloadPlaybackFromDescriptor(
            withChapters([
              for (var i = 0; i <= ContractLimits.maxChapters; i++)
                PluginChapter(title: 'c$i', durationSeconds: 1),
            ]),
          ),
          isNull,
        );
        final spaced = downloadPlaybackFromDescriptor(
          withChapters(const [
            PluginChapter(title: 'A\tB\u202E', durationSeconds: 5),
          ]),
        )!;
        final title = ((spaced['chapters']! as List).single as Map)['title'];
        expect(title, isNot(contains('\u202E')));
        expect(title, isNot(contains('\t')));
      });

      test('the book source reads what the enqueuer wrote', () async {
        final m = await metadata(
          withChapters(const [
            PluginChapter(title: 'One', durationSeconds: 60),
          ]),
        );
        final rig = DownloadPlaybackRig();
        addTearDown(rig.close);
        final id = await rig.enqueue(
          'Played',
          files: 1,
          metadataJson: jsonEncode(m),
        );
        final book = await rig.source.open(id);
        expect(book.files.single.duration, const Duration(seconds: 60));
        expect(book.chapters.single.title, 'One');
        expect(book.chapters.single.end, const Duration(seconds: 60));
      });
    });

    test('free, owned and credit paths are the same call', () async {
      // The enqueuer has no notion of how the title became the user's: three
      // titles started the same way all end queued.
      for (final id in ['free', 'owned', 'spent']) {
        final t = PluginTitle(
          pluginId: 'mock-store',
          pluginName: 'Mock Store',
          sourceId: id,
        );
        expect(await enqueuer.start(t, bookTitle: id), isA<DownloadStarted>());
      }
      expect(sink.entries, hasLength(3));
      expect(enqueued, hasLength(3));
    });

    test('an encrypted descriptor saves its key under the book id', () async {
      descriptors.handler = (_) async => StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000], encrypted: true),
      );
      await start();
      expect(keys.saved, [('book-1', 'mock-store')]);
    });

    test('a plain descriptor saves no key', () async {
      await start();
      expect(keys.saved, isEmpty);
    });
  });

  group('double tap and retry', () {
    test('two taps at once share one call and one entry', () async {
      final gate = Completer<StartDescriptorResult>();
      descriptors.handler = (_) => gate.future;
      final a = start();
      final b = start();
      gate.complete(StartDescriptorFetched(_valid()));
      expect(await a, same(await b));
      expect(descriptors.calls, 1);
      expect(sink.entries, hasLength(1));
    });

    test('a tap after success is asked again and merges into the open entry, '
        'never answered from memory (the entry may be gone)', () async {
      await start();
      final again = await start();
      expect(again, isA<DownloadStarted>());
      expect((again as DownloadStarted).alreadyQueued, isTrue);
      expect(sink.entries, hasLength(1));
    });

    test('a tap after the entry was removed enqueues a new one', () async {
      await start();
      sink.entries.clear();
      final again = await start();
      expect(again, isA<DownloadStarted>());
      expect(sink.entries, hasLength(1), reason: 'a stored row, not a memory');
    });

    test('a crash between acquisition and enqueue retries the download '
        'only, queues once, and never reaches acquire', () async {
      sink.failures.add(StateError('crash'));
      final first = await start();
      expect(first, isA<DownloadWillRetry>());
      expect(enqueued, isEmpty, reason: 'pending stays until it worked');
      expect(sink.entries, isEmpty);
      final second = await start();
      expect(second, isA<DownloadStarted>());
      expect(sink.entries, hasLength(1));
      expect(enqueued, [_title]);
    });

    test('a new enqueuer after a restart merges into the open entry', () async {
      await start();
      final again = AcquisitionEnqueuer(
        descriptors: descriptors,
        manager: sink,
      );
      final out = await again.start(_title, bookTitle: 'Dracula');
      expect((out as DownloadStarted).alreadyQueued, isTrue);
      expect(sink.entries, hasLength(1));
      again.dispose();
    });

    test(
      'a descriptor call failure will retry and keeps the pending',
      () async {
        descriptors.handler = (_) async =>
            const StartDescriptorFailed('network');
        final out = await start();
        expect(out, isA<DownloadWillRetry>());
        expect((out as DownloadWillRetry).code, 'network');
        expect(sink.requests, isEmpty);
        expect(enqueued, isEmpty);
        descriptors.handler = (_) async => StartDescriptorFetched(_valid());
        expect(await start(), isA<DownloadStarted>());
        expect(enqueued, [_title]);
      },
    );

    test('a thrown descriptor call counts as a retryable failure', () async {
      descriptors.handler = (_) async => throw StateError('boom');
      expect(await start(), isA<DownloadWillRetry>());
    });

    test('a key that cannot be saved retries and saves it on merge', () async {
      descriptors.handler = (_) async => StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000], encrypted: true),
      );
      keys.failures.add(StateError('locked'));
      final first = await start();
      expect((first as DownloadWillRetry).code, 'secure-storage');
      expect(enqueued, isEmpty);
      final second = await start();
      expect((second as DownloadStarted).alreadyQueued, isTrue);
      expect(keys.saved, [('book-1', 'mock-store')]);
      expect(sink.entries, hasLength(1));
    });

    test('changes fire once per finished start', () async {
      final seen = <PluginTitle>[];
      final sub = enqueuer.changes.listen(seen.add);
      await start();
      await pumpEventQueue();
      expect(seen, [_title]);
      await sub.cancel();
    });
  });

  group('rejected descriptors', () {
    for (final reason in ['invalid-descriptor', 'unsupported-cipher']) {
      test('the contract refused it ($reason)', () async {
        descriptors.handler = (_) async =>
            StartDescriptorFailed('plugin-fault', reason: reason);
        final out = await start();
        expect(out, isA<DownloadDescriptorRejected>());
        expect((out as DownloadDescriptorRejected).code, reason);
        expect(out.message, DownloadStartStrings.rejected);
        expect(sink.requests, isEmpty);
        expect(keys.saved, isEmpty);
        expect(enqueued, isEmpty);
      });
    }

    test('a plugin fault of another kind is retryable', () async {
      descriptors.handler = (_) async =>
          const StartDescriptorFailed('plugin-fault', reason: 'timeout');
      expect(await start(), isA<DownloadWillRetry>());
    });

    final cases = <String, DownloadDescriptor>{
      'no files': DownloadManagerRig.descriptor(sizes: []),
      'too many files': DownloadManagerRig.descriptor(
        files: DownloadLimits.maxFiles + 1,
        sizeBytes: 10,
      ),
      'file too large': DownloadManagerRig.descriptor(
        sizes: [DownloadLimits.maxFileBytes + 1],
      ),
      'total too large': DownloadManagerRig.descriptor(
        sizes: List.filled(6, DownloadLimits.maxFileBytes),
      ),
      'gcm file too large': DownloadDescriptor(
        files: [
          DownloadFile(
            url: Uri.https('files.example', '/a.mp3'),
            sizeBytes: DownloadLimits.maxGcmFileBytes + 1,
            mimeType: 'audio/mpeg',
          ),
        ],
        contentKey: ContentKey(
          scheme: ContentKeyScheme.aes256Gcm,
          key: List.filled(32, 7),
          iv: List.filled(12, 1),
        ),
      ),
    };
    cases.forEach((name, descriptor) {
      test('limits: $name, nothing stored before the manager', () async {
        descriptors.handler = (_) async => StartDescriptorFetched(descriptor);
        final out = await start();
        expect(out, isA<DownloadDescriptorRejected>());
        expect(
          (out as DownloadDescriptorRejected).code,
          DownloadLimits.rejectionCode,
        );
        expect(sink.requests, isEmpty, reason: 'checked before enqueue');
        expect(keys.saved, isEmpty);
        expect(enqueued, isEmpty);
        expect(sink.entries, isEmpty);
      });
    });

    test('a manager that refuses by limits is a rejection too', () async {
      final refusing = _RefusingSink();
      final e = AcquisitionEnqueuer(
        descriptors: descriptors,
        manager: refusing,
      );
      final out = await e.start(_title, bookTitle: 'Dracula');
      expect(out, isA<DownloadDescriptorRejected>());
      expect(keys.saved, isEmpty);
      e.dispose();
    });
  });

  _controllerTests();

  group('with the real manager', () {
    late DownloadManagerRig rig;
    setUp(() => rig = DownloadManagerRig());
    tearDown(() => rig.close());

    test('queues once however often it is started', () async {
      final e = AcquisitionEnqueuer(
        descriptors: descriptors,
        manager: DownloadManagerSink(rig.manager),
      );
      expect(
        await e.start(_title, bookTitle: 'Dracula'),
        isA<DownloadStarted>(),
      );
      final e2 = AcquisitionEnqueuer(
        descriptors: descriptors,
        manager: DownloadManagerSink(rig.manager),
      );
      final out = await e2.start(_title, bookTitle: 'Dracula');
      expect((out as DownloadStarted).alreadyQueued, isTrue);
      expect(await rig.store.queue(), hasLength(1));
      e.dispose();
      e2.dispose();
    });
  });
}

final class _World {
  _World() : clock = FakeClock(DateTime.utc(2026, 3, 5)) {
    store = InMemoryAcquisitionAuditStore(
      redact: (_, text) => text,
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    pending = PendingAcquisitions(
      entitlement: entitlement,
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: store,
    );
    enqueuer = AcquisitionEnqueuer(
      descriptors: descriptors,
      manager: sink,
      onEnqueued: pending.forget,
    );
    pending.downloads = enqueuer;
    controller = AcquisitionController(
      generations: FakePluginGenerations(),
      title: _title,
      header: const AcquisitionHeader(title: 'Dracula', authors: ['B']),
      details: FakeDetailsPort.returning(
        const AcquisitionDetails(
          title: 'Dracula',
          methods: ['credit'],
          credits: 1,
        ),
      ),
      account: FakeAccountPort.returning(
        AccountSnapshot(
          account: const AcquisitionAccount.signedIn(balance: 3),
          updatedAt: clock.now(),
        ),
      ),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: store,
      acquirer: acquirer,
      entitlement: entitlement,
      pending: pending,
      signIn: FakeSignInPort(),
      downloads: enqueuer,
    );
  }

  final FakeClock clock;
  late final InMemoryAcquisitionAuditStore store;
  late final PendingAcquisitions pending;
  late final AcquisitionEnqueuer enqueuer;
  late final AcquisitionController controller;
  final sink = FakeDownloadSink();
  final descriptors = FakeDownloadDescriptorPort.returning(_valid());
  final acquirer = FakeAcquirePort.answering(
    const AcquireAccepted(pending: false),
  );
  var entitled = const EntitlementVerified() as EntitlementAnswer;
  late final entitlement = FakeEntitlementPort((_) async => entitled);
  var _ids = 0;

  Future<AcquisitionState> spend() async {
    await controller.load();
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    return controller.acquire((await controller.confirm())!);
  }

  void dispose() {
    controller.dispose();
    pending.dispose();
    enqueuer.dispose();
  }
}

void _controllerTests() {
  group('with the controller', () {
    late _World w;
    setUp(() => w = _World());
    tearDown(() => w.dispose());

    test('acquire then download: one spend, one entry', () async {
      final s = await w.spend();
      expect(s, isA<AcquisitionDownload>());
      expect(s.message, 'Added to downloads');
      expect(w.acquirer.calls, hasLength(1));
      expect(w.sink.entries, hasLength(1));
      final row = (await w.store.list()).single;
      expect(row.outcome.name, 'completed');
    });

    test('download start fails: owned, retry, never respent', () async {
      w.descriptors.handler = (_) async =>
          const StartDescriptorFailed('network');
      final s = await w.spend();
      expect(s.message, 'This book is available. Download will retry.');
      expect(s.actionLabel, 'Download now');
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      w.descriptors.handler = (_) async => StartDescriptorFetched(_valid());
      await w.controller.startDownload();
      expect(w.controller.state.message, 'Added to downloads');
      expect(w.acquirer.calls, hasLength(1), reason: 'no second spend');
      expect(w.sink.entries, hasLength(1));
    });

    test(
      'invalid descriptor: attributed, none enqueued, spend recorded',
      () async {
        w.descriptors.handler = (_) async => const StartDescriptorFailed(
          'plugin-fault',
          reason: 'invalid-descriptor',
        );
        final s = await w.spend();
        expect(s, isA<AcquisitionDownload>());
        expect((s as AcquisitionDownload).pluginName, 'Mock Store');
        expect(s.actionLabel, isNull);
        expect(w.sink.requests, isEmpty);
        expect((await w.store.list()).single.outcome.name, 'completed');
      },
    );

    test('a pending title is enqueued once verified, then forgotten', () async {
      w.acquirer.handler = (_) async => const AcquireAccepted(pending: true);
      w.entitled = const EntitlementDenied();
      w.descriptors.handler = (_) async =>
          const StartDescriptorFailed('network');
      await w.spend();
      expect(w.pending.find(_title), isNotNull);
      w.entitled = const EntitlementVerified();
      for (var i = 0; i < 40; i++) {
        w.clock.advance(const Duration(seconds: 1));
        await pumpEventQueue();
      }
      expect(w.sink.entries, isEmpty, reason: 'descriptor call failed');
      expect(w.pending.find(_title), isNotNull, reason: 'kept for the retry');
      expect(
        w.controller.state.message,
        'This book is available. Download will retry.',
      );
      w.descriptors.handler = (_) async => StartDescriptorFetched(_valid());
      await w.controller.startDownload();
      expect(w.sink.entries, hasLength(1));
      expect(w.pending.find(_title), isNull, reason: 'forgotten after success');
      expect(w.acquirer.calls, hasLength(1));
    });
  });
}

final class _RefusingSink implements DownloadEnqueueSink {
  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) async =>
      const EnqueueRejected(DownloadLimitViolation.fileTooLarge);
}
