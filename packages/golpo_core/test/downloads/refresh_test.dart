@Timeout(Duration(seconds: 30))
library;

// Descriptor refresh (task 3.10; design D10; spec "Expired and refused
// links"): the triggers, structural equality, the cap, one refresh per
// entry, pause/cancel/hold during a refresh, the mapping of plugin errors,
// and a scan for secrets.

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_descriptor_source.dart';

void main() {
  late DownloadManagerRig rig;

  setUp(() => rig = DownloadManagerRig());
  tearDown(() => rig.close());

  DateTime inMinutes(int minutes) =>
      rig.clock.now().add(Duration(minutes: minutes));

  DownloadDescriptor desc(
    String slug, {
    List<int> sizes = const [1000],
    DateTime? expiresAt,
    List<String?>? hashes,
    bool encrypted = false,
  }) => DownloadManagerRig.descriptor(
    slug: slug,
    sizes: sizes,
    expiresAt: expiresAt,
    hashes: hashes,
    encrypted: encrypted,
  );

  Future<DownloadRecord> record(String title) async =>
      (await rig.store.find(rig.idOf(title)))!;

  FakeDescriptorSource source() => rig.refreshSource;

  /// Enqueues [title] (one 1000-byte file unless [sizes]) and reports
  /// [bytes] with ETag `"v1"`.
  Future<void> running(
    String title, {
    List<int> sizes = const [1000],
    int bytes = 400,
    DateTime? expiresAt,
    bool encrypted = false,
  }) async {
    await rig.enqueue(
      title,
      descriptor: desc(
        title,
        sizes: sizes,
        expiresAt: expiresAt ?? inMinutes(60),
        encrypted: encrypted,
      ),
    );
    rig.engine.emit(
      TransferProgress(
        rig.transferOf(title, 0),
        bytesDone: bytes,
        etag: '"v1"',
      ),
    );
    await rig.settle();
  }

  void reject(String title, [int ordinal = 0]) => rig.engine.fail(
    rig.transferOf(title, ordinal),
    TransferFailureKind.linkRejected,
  );

  group('triggers', () {
    test('a descriptor expiring within the margin refreshes before the first '
        'file starts', () async {
      source().answer(desc('A-fresh', expiresAt: inMinutes(60)));
      var startsAtCall = -1;
      source().onCall = (_) => startsAtCall = rig.engine.started.length;
      await rig.enqueue(
        'A',
        descriptor: desc(
          'A',
          expiresAt: rig.clock.now().add(const Duration(seconds: 30)),
        ),
      );
      expect(source().calls, [rig.idOf('A')]);
      expect(startsAtCall, 0, reason: 'getDownload came before any start');
      expect(rig.engine.started.single.url.path, '/A-fresh/0.mp3');
    });

    test(
      'a descriptor without expiry or far from it does not refresh',
      () async {
        await rig.enqueue('A', descriptor: desc('A'));
        await rig.enqueue('B', descriptor: desc('B', expiresAt: inMinutes(5)));
        expect(source().calls, isEmpty);
        expect(rig.engine.started, hasLength(2));
      },
    );

    test('resume after expiry refreshes first and continues from the saved '
        'offset with the new URL and the validators', () async {
      await running('A', expiresAt: inMinutes(10));
      await rig.pause('A');
      rig.clock.advance(const Duration(minutes: 20));
      source().answer(desc('A-fresh', expiresAt: inMinutes(60)));
      await rig.manager.resume(rig.idOf('A'));
      await rig.settle();
      expect(source().calls, hasLength(1));
      final last = rig.engine.started.last;
      expect(last.url.path, '/A-fresh/0.mp3');
      expect(last.offset, 400);
      expect(last.etag, '"v1"');
    });

    test('a refused link (401, 403, 410) refreshes and resumes, keeping the '
        'bytes and not spending a transfer attempt', () async {
      await running('A');
      source().answer(desc('A-fresh'));
      reject('A');
      await rig.settle();
      expect(source().calls, hasLength(1));
      expect(rig.engine.started, hasLength(2));
      final last = rig.engine.started.last;
      expect(last.url.path, '/A-fresh/0.mp3');
      expect(last.offset, 400);
      expect(last.etag, '"v1"');
      final file = (await record('A')).files.single;
      expect(file.attempts, 1, reason: 'the refresh gave its attempt back');
      expect(rig.refresher.refreshCount(rig.idOf('A')), 1);
      expect(rig.remover.files, isEmpty);
    });

    test('the refreshed link refused before any byte fails the entry with '
        'link-rejected ("refreshes once")', () async {
      await running('A');
      source().answer(desc('A-fresh'));
      reject('A');
      await rig.settle();
      reject('A');
      await rig.settle();
      expect(source().calls, hasLength(1));
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'link-rejected');
      expect(r.entry.attentionFix, DownloadManager.retryFix);
      expect(r.files.single.bytesDone, 400);
    });

    test('a refreshed link that worked and is refused later refreshes '
        'again', () async {
      await running('A');
      source().answer(desc('A-fresh'));
      reject('A');
      await rig.settle();
      rig.engine.progress(rig.transferOf('A', 0), 600);
      await rig.settle();
      reject('A');
      await rig.settle();
      expect(source().calls, hasLength(2));
      expect(rig.engine.started.last.offset, 600);
    });

    test('a later file whose descriptor has expired by then refreshes before '
        'it starts; complete files are not fetched again', () async {
      source().answer(desc('A-fresh', sizes: [1000, 1000]));
      await rig.enqueue(
        'A',
        descriptor: desc('A', sizes: [1000, 1000], expiresAt: inMinutes(10)),
      );
      rig.clock.advance(const Duration(minutes: 20));
      rig.engine.complete(rig.transferOf('A', 0));
      await rig.settle();
      expect(source().calls, hasLength(1));
      expect(rig.engine.started.map((r) => r.ordinal), [0, 1]);
      expect(rig.engine.started.last.url.path, '/A-fresh/1.mp3');
    });
  });

  group('structural equality', () {
    final now = DateTime.utc(2026, 12, 1);

    DownloadRecord stored(DownloadDescriptor d) => DownloadRecord(
      DownloadEntry(
        id: 'e',
        kind: DownloadKind.audiobook,
        bookId: 'b',
        pluginId: rigPluginId,
        itemId: 'i',
        title: 't',
        state: DownloadEntryState.active,
        queueOrder: 0,
        cellularOnce: false,
        enqueuedAt: now,
        updatedAt: now,
        encryptionScheme: d.contentKey?.scheme.wireName,
      ),
      [
        for (var i = 0; i < d.files.length; i++)
          DownloadFileEntry(
            entryId: 'e',
            ordinal: i,
            state: DownloadFileState.pending,
            sizeBytes: d.files[i].sizeBytes,
            sha256: d.files[i].sha256,
            mimeType: d.files[i].mimeType,
            bytesDone: 0,
            attempts: 0,
            updatedAt: now,
          ),
      ],
    );

    DownloadDescriptor build({
      List<int> sizes = const [100, 200],
      List<String?> hashes = const [null, null],
      String mime = 'audio/mpeg',
      String slug = 'a',
      ContentKey? key,
      List<List<int>?>? ivs,
    }) => DownloadDescriptor(
      files: [
        for (var i = 0; i < sizes.length; i++)
          DownloadFile(
            url: Uri.https(rigFileHost, '/$slug/$i'),
            sizeBytes: sizes[i],
            mimeType: mime,
            sha256: hashes[i],
            headers: {'authorization': 'Bearer $slug'},
            iv: ivs?[i],
          ),
      ],
      contentKey: key,
      expiresAt: now,
    );

    final hash = 'a' * 64;
    final ctr = ContentKey(
      scheme: ContentKeyScheme.aes256Ctr,
      key: List.filled(32, 7),
      iv: List.filled(16, 1),
    );

    RefreshMismatch? compare(DownloadDescriptor was, DownloadDescriptor now) =>
        compareRefreshedDescriptor(stored(was), was, now);

    test('URLs, headers and expiry may change', () {
      final was = build(hashes: [hash, null], key: ctr);
      final now = DownloadDescriptor(
        files: build(slug: 'b', hashes: [hash, null], key: ctr).files,
        contentKey: ctr,
        expiresAt: DateTime.utc(2027),
      );
      expect(compare(was, now), isNull);
    });

    test('each mismatch class is found', () {
      final base = build(hashes: [hash, null]);
      expect(
        compare(base, build(sizes: [100], hashes: [hash])),
        RefreshMismatch.fileCount,
      );
      expect(
        compare(
          base,
          build(sizes: [100, 200, 300], hashes: [hash, null, null]),
        ),
        RefreshMismatch.fileCount,
      );
      expect(
        compare(base, build(sizes: [100, 201], hashes: [hash, null])),
        RefreshMismatch.size,
      );
      expect(
        compare(base, build(sizes: [200, 100], hashes: [hash, null])),
        RefreshMismatch.size,
        reason: 'order',
      );
      expect(
        compare(base, build(hashes: ['b' * 64, null])),
        RefreshMismatch.checksum,
      );
      expect(
        compare(base, build(hashes: [null, null])),
        RefreshMismatch.checksum,
        reason: 'a hash that disappears',
      );
      expect(
        compare(base, build(hashes: [hash, hash])),
        RefreshMismatch.checksum,
        reason: 'a hash that appears',
      );
      expect(
        compare(base, build(hashes: [hash, null], mime: 'audio/mp4')),
        RefreshMismatch.mimeType,
      );
      expect(
        compare(base, build(hashes: [hash, null], key: ctr)),
        RefreshMismatch.encryption,
      );
    });

    test('the key, scheme and IVs may not change', () {
      final was = build(key: ctr);
      expect(compare(was, build()), RefreshMismatch.encryption);
      expect(
        compare(
          was,
          build(
            key: ContentKey(
              scheme: ContentKeyScheme.aes128Ctr,
              key: List.filled(16, 7),
              iv: List.filled(16, 1),
            ),
          ),
        ),
        RefreshMismatch.encryption,
      );
      expect(
        compare(
          was,
          build(
            key: ContentKey(
              scheme: ContentKeyScheme.aes256Ctr,
              key: List.filled(32, 8),
              iv: List.filled(16, 1),
            ),
          ),
        ),
        RefreshMismatch.key,
      );
      expect(
        compare(
          was,
          build(
            key: ContentKey(
              scheme: ContentKeyScheme.aes256Ctr,
              key: List.filled(32, 7),
              iv: List.filled(16, 2),
            ),
          ),
        ),
        RefreshMismatch.iv,
      );
      final perFileKey = ContentKey(
        scheme: ContentKeyScheme.aes256Ctr,
        key: List.filled(32, 7),
        perFile: true,
      );
      expect(
        compare(
          was,
          build(key: perFileKey, ivs: [List.filled(16, 1), List.filled(16, 1)]),
        ),
        RefreshMismatch.iv,
        reason: 'book IV to per-file IVs',
      );
      final perFile = build(
        key: perFileKey,
        ivs: [List.filled(16, 1), List.filled(16, 2)],
      );
      expect(
        compare(
          perFile,
          build(key: perFileKey, ivs: [List.filled(16, 1), List.filled(16, 3)]),
        ),
        RefreshMismatch.iv,
      );
      expect(
        compare(
          perFile,
          build(key: perFileKey, ivs: [List.filled(16, 1), List.filled(16, 2)]),
        ),
        isNull,
      );
    });

    test('a changed descriptor is refused: needs attention, partial data '
        'kept, no transfer, no key written', () async {
      final vault = FakeDownloadKeyVault();
      await rig.close();
      rig = DownloadManagerRig(keyVault: vault);
      await running('A', sizes: [1000, 1000], encrypted: true);
      final material = FileKeyMaterial(
        scheme: ContentKeyScheme.aes256Ctr,
        key: List.filled(32, 7),
        iv: List.filled(16, 1),
      );
      vault.put(rig.idOf('A'), 0, material);
      source().answer(desc('A-fresh', sizes: [1000, 999], encrypted: true));
      reject('A');
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'descriptor-changed');
      expect(r.entry.stateReason, DownloadManager.descriptorMismatch);
      expect(r.files.first.bytesDone, 400);
      expect(r.files.first.state, DownloadFileState.pending);
      expect(r.files.first.etag, '"v1"');
      expect(rig.engine.started, hasLength(1));
      expect(rig.remover.files, isEmpty);
      expect(vault.holdsKeysOf(rig.idOf('A')), isTrue);
      final kept = await vault.read(r.entry, 0);
      expect(kept!.key, List.filled(32, 7));
    });

    test('a changed key is refused as well', () async {
      await running('A', encrypted: true);
      source().answer(
        DownloadDescriptor(
          files: desc('A-fresh').files,
          contentKey: ContentKey(
            scheme: ContentKeyScheme.aes256Ctr,
            key: List.filled(32, 9),
            iv: List.filled(16, 1),
          ),
        ),
      );
      reject('A');
      await rig.settle();
      expect((await record('A')).entry.stateReason, 'descriptor-changed');
    });

    test('a refreshed descriptor over the limits is refused', () async {
      await running('A');
      source().answer(
        desc('A-fresh', sizes: [DownloadLimits.maxFileBytes + 1]),
      );
      reject('A');
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, DownloadLimits.rejectionCode);
    });
  });

  group('the cap', () {
    test('at most 3 getDownload calls per entry per run, then '
        'needs attention', () async {
      await running('A');
      source().answer(desc('A-fresh'));
      for (var i = 0; i < 3; i++) {
        rig.engine.progress(rig.transferOf('A', 0), 500 + i * 10);
        await rig.settle();
        reject('A');
        await rig.settle();
      }
      expect(source().calls, hasLength(3));
      expect(
        (await record('A')).entry.state,
        DownloadEntryState.active,
        reason: 'the third refresh was accepted',
      );
      rig.engine.progress(rig.transferOf('A', 0), 900);
      await rig.settle();
      reject('A');
      await rig.settle();
      expect(source().calls, hasLength(3));
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'refresh-limit');
      expect(r.files.single.bytesDone, 900);
    });

    test('a user retry starts a new run', () async {
      await running('A');
      source().failWith(DescriptorFetchError.refused);
      reject('A');
      await rig.settle();
      expect((await record('A')).entry.stateReason, 'refresh-failed');
      source().answer(desc('A-fresh'));
      await rig.manager.retry(rig.idOf('A'));
      await rig.settle();
      expect(source().calls, hasLength(2));
      expect(rig.engine.started.last.url.path, '/A-fresh/0.mp3');
      expect(rig.engine.started.last.offset, 400);
    });

    test('transient failures are retried after a delay and count toward the '
        'cap', () async {
      await running('A');
      reject('A');
      await pumpEventQueue();
      expect(source().calls, hasLength(1));
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await pumpEventQueue();
      expect(source().calls, hasLength(2));
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await rig.settle();
      expect(source().calls, hasLength(3));
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'refresh-failed');
      expect(r.entry.attentionFix, DownloadManager.retryFix);
    });

    test('a source that throws counts as transient', () async {
      await running('A');
      source().throws = StateError('https://secret.example/x?sig=1');
      reject('A');
      await pumpEventQueue();
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await pumpEventQueue();
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await rig.settle();
      expect(source().calls, hasLength(3));
      expect((await record('A')).entry.stateReason, 'refresh-failed');
    });
  });

  group('one refresh at a time', () {
    test(
      'concurrent requests for one entry share one getDownload call',
      () async {
        final fake = FakeDescriptorSource()..gate = Completer<void>();
        fake.answer(desc('A'));
        final refresher = DescriptorRefresher(
          fake,
          clock: FakeClock(DateTime.utc(2026)),
        );
        await running('A');
        final r = await record('A');
        final current = desc('A');
        final first = refresher.refresh(r, current);
        final second = refresher.refresh(r, current);
        expect(refresher.isRefreshing(r.entry.id), isTrue);
        fake.gate!.complete();
        final outcomes = await Future.wait([first, second]);
        expect(fake.calls, hasLength(1));
        expect(identical(outcomes[0], outcomes[1]), isTrue);
        expect(outcomes[0], isA<RefreshAccepted>());
        expect(refresher.refreshCount(r.entry.id), 1);
        expect(refresher.isRefreshing(r.entry.id), isFalse);
      },
    );

    test('pause during a refresh drops the late result; resume refreshes '
        'again', () async {
      await running('A');
      source()
        ..answer(desc('A-fresh'))
        ..gate = Completer<void>();
      reject('A');
      await pumpEventQueue();
      expect(source().calls, hasLength(1));
      expect(await rig.manager.pause(rig.idOf('A')), isA<ControlDone>());
      expect(source().tokens.single.isCancelled, isTrue);
      source().gate!.complete();
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.paused);
      expect(r.files.single.bytesDone, 400);
      expect(rig.engine.started, hasLength(1));
      source().gate = null;
      await rig.manager.resume(rig.idOf('A'));
      await rig.settle();
      expect(source().calls, hasLength(2), reason: 'the link is still stale');
      expect(rig.engine.started.last.url.path, '/A-fresh/0.mp3');
    });

    test('cancel during a refresh drops the late result', () async {
      await running('A');
      source()
        ..answer(desc('A-fresh'))
        ..gate = Completer<void>();
      reject('A');
      await pumpEventQueue();
      expect(await rig.manager.cancel(rig.idOf('A')), isA<ControlDone>());
      source().gate!.complete();
      await rig.settle();
      expect(await rig.store.find(rig.idOf('A')), isNull);
      expect(rig.engine.started, hasLength(1));
    });

    test('going offline during a refresh holds the entry and drops the '
        'result', () async {
      await running('A');
      source()
        ..answer(desc('A-fresh'))
        ..gate = Completer<void>();
      reject('A');
      await pumpEventQueue();
      rig.connectivity.kind = NetworkKind.offline;
      await pumpEventQueue();
      source().gate!.complete();
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.waiting);
      expect(r.entry.stateReason, WaitingReason.network.code);
      expect(rig.engine.started, hasLength(1));
    });

    test('no refresh while paused or waiting', () async {
      await running('A', expiresAt: inMinutes(10));
      await rig.pause('A');
      await rig.enqueue('B', descriptor: desc('B', expiresAt: inMinutes(10)));
      rig.connectivity.kind = NetworkKind.offline;
      await rig.settle();
      rig.clock.advance(const Duration(hours: 2));
      await rig.settle();
      expect(source().calls, isEmpty);
      expect((await record('A')).entry.state, DownloadEntryState.paused);
      expect((await record('B')).entry.state, DownloadEntryState.waiting);
    });
  });

  group('mapping', () {
    test('auth-required: needs attention with Sign in; signing in resumes '
        'the plugin\'s entries', () async {
      await running('A');
      await running('B');
      source().failWith(DescriptorFetchError.authRequired);
      reject('A');
      reject('B');
      await rig.settle();
      for (final t in ['A', 'B']) {
        final r = await record(t);
        expect(r.entry.state, DownloadEntryState.needsAttention);
        expect(r.entry.stateReason, 'auth-required');
        expect(r.entry.attentionFix, DownloadManager.signInFix);
      }
      source().answer(desc('fresh'));
      expect(await rig.manager.resumeAfterSignIn('other.plugin'), 0);
      expect(await rig.manager.resumeAfterSignIn(rigPluginId), 2);
      await rig.settle();
      expect(source().calls, hasLength(4));
      expect(await rig.titlesIn(DownloadEntryState.active), ['A', 'B']);
    });

    test('auth-required after a restart: the same fix, and the sign-in resumes '
        'it (SRD-403)', () async {
      await rig.close();
      var signedOut = true;
      rig = DownloadManagerRig(
        descriptorLookup: (_) async => signedOut
            ? throw const DescriptorLookupRefused(RefreshAttention.signIn)
            : desc('fresh'),
      );
      await running('A');
      await rig.kill();
      await rig.launch();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'auth-required');
      expect(r.entry.attentionFix, DownloadManager.signInFix);
      expect(rig.engine.started, isEmpty);
      signedOut = false;
      expect(await rig.manager.resumeAfterSignIn(rigPluginId), 1);
      await rig.settle();
      expect(await rig.titlesIn(DownloadEntryState.active), ['A']);
      expect(rig.engine.started.single.url.path, '/fresh/0.mp3');
    });

    test('only an account failure has an account fix', () {
      RefreshAttention? of(DescriptorFetchError error, {bool account = true}) =>
          accountAttentionOf(
            DescriptorFetchFailed(error, pluginHasAccount: account),
          );
      const auth = DescriptorFetchError.authRequired;
      const entitled = DescriptorFetchError.notEntitled;
      expect(of(auth), RefreshAttention.signIn);
      expect(of(auth, account: false), RefreshAttention.settingsAuth);
      expect(of(entitled), RefreshAttention.notEntitled);
      expect(
        of(entitled, account: false),
        RefreshAttention.settingsNotEntitled,
      );
      for (final other in DescriptorFetchError.values) {
        if (other != auth && other != entitled) expect(of(other), isNull);
      }
    });

    test('not-entitled: needs attention, never retried on its own', () async {
      await running('A');
      source().failWith(DescriptorFetchError.notEntitled);
      reject('A');
      await rig.settle();
      rig.clock.advance(const Duration(hours: 1));
      await rig.settle();
      expect(source().calls, hasLength(1));
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.needsAttention);
      expect(r.entry.stateReason, 'not-entitled');
      expect(rig.engine.started, hasLength(1));
    });

    test('a plugin that cannot be called: needs attention at once', () async {
      await running('A');
      source().failWith(DescriptorFetchError.refused);
      reject('A');
      await rig.settle();
      expect(source().calls, hasLength(1));
      expect((await record('A')).entry.stateReason, 'refresh-failed');
    });

    test('offline while the device is offline: waiting, not counted; back '
        'online it refreshes', () async {
      // The refresher alone: an offline answer while offline is not counted.
      final fake = FakeDescriptorSource()
        ..failWith(DescriptorFetchError.offline);
      final refresher = DescriptorRefresher(fake, clock: rig.clock);
      await running('A');
      final outcome = await refresher.refresh(
        await record('A'),
        desc('A'),
        offline: () => true,
      );
      expect(outcome, isA<RefreshWaitOffline>());
      expect(refresher.refreshCount(rig.idOf('A')), 0);

      // Through the manager: the network drops while getDownload runs.
      source()
        ..failWith(DescriptorFetchError.offline)
        ..onCall = (_) => rig.connectivity.kind = NetworkKind.offline;
      reject('A');
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.waiting);
      expect(r.entry.stateReason, WaitingReason.network.code);
      expect(r.files.single.bytesDone, 400);
      source()
        ..onCall = null
        ..answer(desc('A-fresh'));
      rig.connectivity.kind = NetworkKind.wifi;
      await rig.settle();
      expect(source().calls, hasLength(2));
      expect(rig.engine.started.last.url.path, '/A-fresh/0.mp3');
      expect(rig.engine.started.last.offset, 400);
    });

    test('offline while the device seems online counts as transient', () async {
      await running('A');
      source().failWith(DescriptorFetchError.offline);
      reject('A');
      await pumpEventQueue();
      expect((await record('A')).entry.state, DownloadEntryState.active);
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await pumpEventQueue();
      expect(source().calls, hasLength(2));
      rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      await rig.settle();
      expect((await record('A')).entry.stateReason, 'refresh-failed');
    });
  });

  test('no URL, header value or key in any log, outcome text or row', () async {
    const sig = 'sig=S3CRETSIG';
    const token = 'Bearer T0KENVALUE';
    final keyBytes = List.filled(32, 0x5a);
    final keyB64 = base64.encode(keyBytes);
    final ivB64 = base64.encode(List.filled(16, 0x3c));
    final key = ContentKey(
      scheme: ContentKeyScheme.aes256Ctr,
      key: keyBytes,
      iv: List.filled(16, 0x3c),
    );
    DownloadDescriptor secret(String slug, {List<int> sizes = const [1000]}) =>
        DownloadDescriptor(
          files: [
            for (var i = 0; i < sizes.length; i++)
              DownloadFile(
                url: Uri.parse('https://$rigFileHost/$slug/$i?$sig'),
                sizeBytes: sizes[i],
                mimeType: 'audio/mpeg',
                headers: {'authorization': token},
              ),
          ],
          contentKey: key,
          expiresAt: inMinutes(60),
        );
    final texts = <String>[];
    final logs = <String>[];
    await runZoned(
      () async {
        for (final (title, answer) in [
          ('A', DescriptorFetched(secret('A-fresh'))),
          ('B', DescriptorFetched(secret('B-fresh', sizes: [5]))),
          ('C', const DescriptorFetchFailed(DescriptorFetchError.authRequired)),
        ]) {
          await rig.enqueue(title, descriptor: secret(title));
          rig.refreshSource.answers
            ..clear()
            ..add(answer);
          texts.add(answer.toString());
          rig.engine.progress(rig.transferOf(title, 0), 10);
          await rig.settle();
          reject(title);
          await rig.settle();
        }
        final fake = FakeDescriptorSource()..answer(secret('D'));
        final refresher = DescriptorRefresher(fake, clock: rig.clock);
        final r = await record('A');
        texts
          ..add((await refresher.refresh(r, secret('A'))).toString())
          ..add(
            (await DescriptorRefresher(
              FakeDescriptorSource()..answer(secret('E', sizes: [7])),
              clock: rig.clock,
            ).refresh(r, secret('A'))).toString(),
          );
        for (final e in await rig.store.queue()) {
          texts.add(
            [e.stateReason, e.attentionFix, e.metadataJson, e.title].join('|'),
          );
          for (final f in await rig.store.files(e.id)) {
            texts.add(
              [f.errorCode, f.etag, f.lastModified, f.sha256].join('|'),
            );
          }
        }
        for (final v in RefreshAttention.values) {
          texts.add('${v.code} ${v.fix} ${v.userMessage}');
        }
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => logs.add(line),
      ),
    );
    final all = [...logs, ...texts].join('\n');
    expect(texts, isNotEmpty);
    for (final needle in [sig, 'S3CRETSIG', 'T0KENVALUE', keyB64, ivB64]) {
      expect(all, isNot(contains(needle)), reason: needle);
    }
    expect(all, isNot(contains('/A-fresh/')));
  });
}
