// The conformance test (task 4.11 of add-plugin-runtime): the well-behaved
// conformance fixture plugin (`test/fixtures/conformance/plugin.js`, TEST
// ONLY) driven through the real gateway, scheduler, sandbox and host
// services against the mock store (`test/support/mock_store.dart`) on the
// hermetic TLS harness.
//
// Everything is real except the world around the host: the store is a local
// TLS server with TEST ONLY certificates, the keychain is the in-memory
// double, the library ports of progress sync are fakes, and the sign-in sheet
// is the real `SignInService` over a fake presenter (`_SheetPresenter`). One plugin serves the whole file as one ordered journey
// (search, details, sign-in, acquire, download, metadata, progress, sign-out,
// then the error paths); a well-behaved plugin must produce no contract
// issue and no fault anywhere on it.
//
// Task 4.14 (entry-point BDD steps) reuses `_World`-style setup: copy the
// wiring in `setUpAll`, or lift it into a support file when a second user
// needs it.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/https_harness.dart';
import '../support/mock_store.dart';

const _pluginId = 'test.conformance.store';

/// Runs the feature's migration steps on a plain database.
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

/// Records which entry points were called and every fault the plugin had.
final class _Observer extends PluginCallObserver {
  final started = <String>[];
  final faults = <PluginFaultEvent>[];

  @override
  void callStarted(int callId, String entryPoint) => started.add(entryPoint);

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

final class _Probe implements ConnectivityProbe {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;
}

/// Fake library ports of progress sync: one list of the plugin's books.
final class _Library implements OwnedBooksPort, LocalProgressPort {
  final books = <String, PluginOwnedBook>{};
  final applied = <String>[];

  @override
  Future<List<PluginOwnedBook>> ownedBooks(String pluginId) async => [
    if (pluginId == _pluginId) ...books.values,
  ];

  @override
  Future<void> applyRemote(
    String pluginId,
    String localBookId, {
    required double positionSeconds,
    required bool finished,
    required DateTime updatedAt,
  }) async {
    applied.add(localBookId);
    books[localBookId] = PluginOwnedBook(
      localBookId: localBookId,
      pluginBookId: books[localBookId]!.pluginBookId,
      positionSeconds: positionSeconds,
      finished: finished,
      updatedAt: updatedAt,
    );
  }
}

final class _Net implements SyncConnectivity {
  @override
  Future<bool> isOnline() async => true;
}

/// Offset of the gateway's clock; a test that rate-limits search moves it on
/// so the back-off (task 4.9) does not leak into the next test.
var _clockSkew = Duration.zero;
late Directory _tmp;
late String _bundleSource;
late PluginManifest _manifest;
late HttpsHarness _https;
late MockStore _store;
late LibraryDatabase _db;
late InMemorySecretRegistry _secrets;
late PluginLogStore _logs;
late PluginStorageService _kv;
late PluginSecureStorageService _secure;
late InMemoryPluginSettingsStore _settings;
late PluginScheduler _scheduler;
late PluginGateway _gateway;
late PluginAccountService _accounts;
late _Observer _observer;
late _Probe _probe;
final _signInSheets = <SignInSheetRequest>[];
final _issueCounts = <String, int>{};

/// The fixture directory, found from the package's own location.
Future<Directory> _conformanceDir() async {
  final barrel = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  return Directory.fromUri(barrel!.resolve('../test/fixtures/conformance/'));
}

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// The sign-in sheet behind the real `SignInService` (task 4.8): it records
/// what the service asked it to show and answers like the system browser
/// does after the user signed in, with the callback URL and a code.
final class _SheetPresenter implements SignInPresenter {
  /// The fixture is signed in as first-party: no warning is ever asked for.
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) => throw StateError('a first-party plugin is never warned about');

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    _signInSheets.add(request);
    return SignInSheetCompleted(
      callbackUrl: '${request.callback.url}?code=$mockStoreSignInCode',
    );
  }
}

/// A successful result with no contract issue (nothing dropped or cut).
T _ok<T>(GatewayResult<T> result, [String? label]) {
  expect(result, isA<GatewaySuccess<T>>(), reason: '$label: $result');
  final success = result as GatewaySuccess<T>;
  expect(
    success.issueCount,
    0,
    reason: '$label: the host dropped or cut something',
  );
  _issueCounts[label ?? '$T'] = success.issueCount;
  return success.value;
}

GatewayError _fails<T>(GatewayResult<T> result, GatewayErrorCode code) {
  expect(result, isA<GatewayFailure<T>>(), reason: '$result');
  final error = result.errorOrNull!;
  expect(error.code, code, reason: '$error');
  return error;
}

DateTime get _hour {
  final now = DateTime.now().toUtc();
  return DateTime.utc(now.year, now.month, now.day, now.hour);
}

/// A time in the past (the host refuses progress stamped in the future).
DateTime _t(int minutes) =>
    _hour.subtract(const Duration(hours: 3)).add(Duration(minutes: minutes));

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _tmp = Directory.systemTemp.createTempSync('golpo-conformance-');
    final dir = await _conformanceDir();
    final bundleFile = File('${dir.path}/plugin.js');
    _bundleSource = bundleFile.readAsStringSync();

    // The manifest exactly as the generator packages it, plus the bundle hash.
    final manifestJson = jsonDecode(
      File('${dir.path}/manifest.json').readAsStringSync(),
    ) as Map<String, Object?>;
    manifestJson['bundle'] = {
      'file': 'plugin.js',
      'sha256': _sha(bundleFile.readAsBytesSync()),
    };
    _manifest = (parseManifestJson(manifestJson) as ManifestParsed).manifest;

    _https = await HttpsHarness.start();
    _store = MockStore(_https);

    _db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(_db));
    }
    _secrets = InMemorySecretRegistry();
    _logs = PluginLogStore(_db, secrets: _secrets);
    _kv = PluginStorageService(_db);
    _secure = PluginSecureStorageService(
      store: InMemorySecureKeyValueStore(),
      secrets: _secrets,
    );
    _settings = InMemoryPluginSettingsStore();
    _probe = _Probe();
    _observer = _Observer();

    final fetch = PluginFetchService(
      pluginId: _pluginId,
      client: _https.client(_manifest.permissions.network),
      appVersion: '1.0.0',
      connectivity: _probe,
      secrets: _secrets,
    );
    final settings = PluginSettingsService(
      store: _settings,
      declarations: (id) => id == _pluginId ? _manifest.settings : null,
    );
    final router = HostServiceRouter()
      ..addAll(_kv.hostMembers)
      ..addAll(_secure.handlers)
      ..addAll(settings.hostMembers)
      ..addAll({'fetch': fetch.handle})
      ..addAll(
        SignInService(
          presenter: _SheetPresenter(),
          manifests: (id) => id == _pluginId ? _manifest : null,
          trust: (_) => TrustLevel.firstParty,
          flavour: SignInFlavour.open,
        ).hostMembers,
      );

    _scheduler = PluginScheduler(
      hostDispatcher: router,
      logSink: _logs,
      observerFor: (_) => _observer,
      beforeLoad: _secure.preloadSecrets,
      signInFlavour: SignInFlavour.open,
    );
    await _scheduler.register(
      PluginBundle.fromManifest(_manifest, bundlePath: bundleFile.path),
    );
    final table = GatewayPluginTable()
      ..put(GatewayPlugin.fromManifest(_manifest));
    _gateway = PluginGateway(
      scheduler: _scheduler,
      plugins: table,
      logSink: _logs,
      secrets: _secrets,
      now: () => DateTime.now().add(_clockSkew),
    );
    _accounts = PluginAccountService(
      gateway: _gateway,
      wipers: [PluginSessionWiper('secure-storage', _secure.clear)],
    );
  });

  tearDownAll(() async {
    await _accounts.dispose();
    await _scheduler.dispose();
    await _logs.dispose();
    await _db.close();
    await _https.close();
    _tmp.deleteSync(recursive: true);
  });

  group('the fixture package', () {
    test(
      'declares every capability, a network, sign-in and secure storage',
      () {
        expect(_manifest.id, _pluginId);
        expect(_manifest.capabilities, PluginCapability.values.toSet());
        expect(_manifest.permissions.network, isNotEmpty);
        expect(_manifest.permissions.signIn, ['login.example.org']);
        expect(_manifest.permissions.secureStorage, isTrue);
        expect(
          {for (final s in _manifest.settings) s.type},
          // The fixture declares API 1.0, which cannot carry a `secret`.
          SettingType.values.toSet()..remove(SettingType.secret),
          reason: 'a setting of each ordinary type',
        );
      },
    );

    test('the generated good packages carry exactly this source', () async {
      final set = FixtureSet.read();
      final wanted = {
        'good/first-party-conformance.golpo': 'first-party',
        'good/unsigned-conformance.golpo': 'unsigned',
      };
      final staging = Directory('${_tmp.path}/staging')..createSync();
      for (final MapEntry(key: file, value: trust) in wanted.entries) {
        final item = set.good.firstWhere((i) => i.file == file);
        expect(item.expected, trust);
        final result = await runPipeline(
          set.fileOf(item),
          staging,
          set.keyring,
        );
        expect(result.rejected, isNull, reason: '$file: ${result.rejected}');
        final verified = result.verified!;
        expect(trustName(verified.trust), trust);
        expect(verified.hashes.bundle, _sha(utf8.encode(_bundleSource)));
        expect(verified.manifest.id, _pluginId);
        expect(verified.manifest.capabilities, _manifest.capabilities);
      }
    });
  });

  group('the journey', () {
    late PluginAccountSnapshot signedIn;

    test('search: the first page, paging, settings and plugin storage', () async {
      final first = _ok(
        await _gateway.search(_pluginId, const PluginSearchQuery(text: 'mock')),
        'search',
      );
      // Default pageSize 10, three pages over the 25 titles.
      expect(first.items, hasLength(10));
      expect(first.nextPage, 'p2');
      final item = first.items.first;
      expect(item.id, 'B006');
      expect(item.title, 'Mock Tale 1');
      expect(item.authors, ['Mock Author']);
      expect(item.narrators, ['Alan Smith']);
      expect(item.durationSeconds, isPositive);
      expect(
        item.coverUrl.toString(),
        'https://cdn.example.org/covers/B006.jpg',
      );
      expect(item.availability, const CreditAvailability(1));

      final second = _ok(
        await _gateway.search(
          _pluginId,
          const PluginSearchQuery(text: 'mock'),
          page: first.nextPage,
        ),
        'search page 2',
      );
      final third = _ok(
        await _gateway.search(
          _pluginId,
          const PluginSearchQuery(text: 'mock'),
          page: second.nextPage,
        ),
        'search page 3',
      );
      expect(second.items, hasLength(10));
      expect(third.items, hasLength(5));
      expect(third.nextPage, isNull);
      final ids = [
        for (final p in [first, second, third]) ...p.items.map((i) => i.id),
      ];
      expect(ids.toSet(), hasLength(25), reason: 'no id repeats across pages');

      // The plugin kept its cursor and a counter in host.storage.
      expect(await _kv.get(_pluginId, 'searchCount'), 3);
      expect(await _kv.get(_pluginId, 'lastSearch'), {
        'text': 'mock',
        'page': 'p3',
        'count': 5,
      });

      // The request carried the declared defaults and the plugin's User-Agent.
      final request = _https.requestsTo(mockStoreApiHost).first;
      expect(request.path, '/v1/search');
      expect(
        request.header('user-agent'),
        'GolpoConformance/1.0 (TEST ONLY; +https://example.org/contact)',
      );

      // A changed setting reaches the store (host.settings).
      _settings
        ..set(_pluginId, 'pageSize', 5)
        ..set(_pluginId, 'region', 'uk')
        ..set(_pluginId, 'adult', true);
      final small = _ok(
        await _gateway.search(
          _pluginId,
          const PluginSearchQuery(text: 'dracula', author: 'stoker'),
        ),
        'search with settings',
      );
      expect(small.items.map((i) => i.id), ['B001', 'B002']);
      expect(small.items.first.availability, const CreditAvailability(1));
      expect(small.items[1].availability, const CreditAvailability(2));
      expect(_store.lastSearchQuery, containsPair('size', '5'));
      expect(_store.lastSearchQuery, containsPair('region', 'uk'));
      expect(_store.lastSearchQuery, containsPair('adult', '1'));
      expect(_store.lastSearchQuery, containsPair('author', 'stoker'));
      _settings
        ..set(_pluginId, 'pageSize', 10)
        ..set(_pluginId, 'region', 'us')
        ..set(_pluginId, 'adult', false);

      // The free title and the preowned one show their availability.
      final tm = _ok(
        await _gateway.search(
          _pluginId,
          const PluginSearchQuery(text: 'time machine'),
        ),
        'search free',
      );
      expect(tm.items.single.availability, isA<FreeAvailability>());
    });

    test('details: description, sample, size and acquire methods', () async {
      final d = _ok(await _gateway.getDetails(_pluginId, 'B001'), 'details');
      expect(d.id, 'B001');
      expect(d.item.title, 'Dracula');
      expect(d.description, 'Dracula, read aloud.');
      expect(d.publisher, 'Mock Audio');
      expect(d.language, 'en');
      expect(d.chapters, hasLength(3));
      expect(
        d.sampleUrl.toString(),
        'https://cdn.example.org/samples/B001.mp3',
      );
      expect(d.sizeBytes, 3000003);
      expect(d.acquireMethods, [AcquireMethod.credit]);
      expect(d.series, isNull);

      final series = _ok(
        await _gateway.getDetails(_pluginId, 'B005'),
        'details with series',
      );
      expect(series.series!.name, 'Austen Collection');
      expect(series.series!.position, 5);

      final free = _ok(await _gateway.getDetails(_pluginId, 'B004'), 'free');
      expect(free.acquireMethods, [AcquireMethod.free]);
      expect(free.item.availability, isA<FreeAvailability>());
    });

    test(
      'sign-in through the account service, then the account summary',
      () async {
        // Signed out first: no token, the plugin says so.
        final before = _ok(await _accounts.refresh(_pluginId), 'getAccount');
        expect(before.state, PluginAccountState.signedOut);

        final result = _ok(await _accounts.signIn(_pluginId), 'signIn');
        signedIn = result;
        expect(result.state, PluginAccountState.signedIn);
        expect(result.summary!.displayName, 'Ann Reader');
        expect(result.summary!.creditBalance, 3);
        expect(result.summary!.ownedCount, 1);

        // The sheet was asked for a sign-in domain with the plugin's callback.
        final sheet = _signInSheets.single;
        final url = sheet.startUrl;
        expect(url.scheme, 'https');
        expect(_manifest.permissions.signIn, contains(url.host));
        expect(
          url.queryParameters['redirect_uri'],
          const SignInCallbackAddress(
            _pluginId,
            flavour: SignInFlavour.open,
          ).url,
        );
        expect(sheet.mode, SignInMode.systemSession);
        expect(_store.exchangedCodes, [mockStoreSignInCode]);

        // Tokens are in secure storage, not in plugin storage.
        expect(await _secure.get(_pluginId, 'accessToken'), isNotNull);
        expect(await _secure.get(_pluginId, 'deviceId'), isNotNull);
        expect(await _kv.keys(_pluginId), isNot(contains('accessToken')));
        final summary = _ok(await _gateway.getAccount(_pluginId), 'getAccount');
        expect(summary.signedIn, isTrue);
      },
    );

    test('acquire: confirmed, balance drops by the cost, idempotent', () async {
      final details = _ok(
        await _gateway.getDetails(_pluginId, 'B001'),
        'details',
      );
      final offer = SpendOffer.fromDetails(
        _pluginId,
        details,
        pluginGeneration: _gateway.scheduler.generationOf(_pluginId).number,
      )!;
      expect(offer.credits, 1);
      // What the app's controller does after the user's tap.
      final confirmation = SpendConfirmationIssuer().issueAfterUserConfirmed(
        offer,
      );
      final result = _ok(
        await _gateway.acquire(_pluginId, 'B001', 'credit', confirmation),
        'acquire',
      );
      expect(result.status, AcquireStatus.owned);
      expect(_store.credits, 2, reason: 'three credits minus the cost of one');
      expect(_store.charges, [(bookId: 'B001', credits: 1)]);

      final after = _ok(
        await _accounts.refresh(_pluginId, force: true),
        'getAccount',
      );
      expect(after.summary!.creditBalance, 2);
      expect(after.summary!.ownedCount, 2);
      expect(signedIn.summary!.creditBalance, 3);

      // The plugin passed the confirmation token on as the idempotency key; a
      // repeated call with the same token must not charge again. The gateway
      // never lets the app spend one confirmation twice, so replay the plugin
      // directly.
      final key = _store.acquireRequests.single.key;
      expect(key, isNotEmpty);
      // The fixture's signature is acquire(id, method, { confirmationToken })
      // and it forwards that token, unchanged, as the idempotency key.
      expect(
        _bundleSource,
        contains('async function acquire(id, method, options)'),
      );
      expect(_bundleSource, contains('options.confirmationToken'));
      expect(
        _bundleSource,
        contains("headers: { 'Idempotency-Key': confirmation }"),
      );
      final replay = await _scheduler.call(
        _pluginId,
        'acquire',
        args: [
          'B001',
          'credit',
          {'confirmationToken': key},
        ],
      );
      expect(replay, {'status': 'owned'});
      expect(_store.acquireRequests, hasLength(2));
      expect(_store.charges, hasLength(1));
      expect(_store.credits, 2);
    });

    test(
      'download: descriptor validated, key registered and not logged',
      () async {
        final d = _ok(
          await _gateway.getDownload(_pluginId, 'B001'),
          'download',
        );
        expect(d.files, hasLength(3));
        expect(d.files.first.url.host, 'cdn.example.org');
        expect(d.files.first.mimeType, 'audio/mpeg');
        expect(d.files.first.headers, {
          'x-download-token': mockStoreDownloadSecret,
        });
        expect(d.chapters, hasLength(3));
        expect(d.contentKey!.scheme, ContentKeyScheme.aes128Ctr);
        expect(d.contentKey!.key, mockStoreKey);
        expect(d.contentKey!.iv, mockStoreIv);
        expect(d.expiresAt!.isAfter(DateTime.now()), isTrue);
        expect(d.needsRefresh(DateTime.now()), isFalse);

        // The key and the header value are registered secrets, so even a log
        // entry the plugin wrote about the answer (it logs it at debug) is
        // redacted on export.
        final exported = await _logs.export(_pluginId);
        expect(
          exported.where((e) => e.message == 'download answer'),
          isNotEmpty,
          reason: 'the plugin logged the answer',
        );
        final text = exported
            .map((e) => '${e.message} ${e.fieldsJson}')
            .join('\n');
        expect(text, isNot(contains(base64.encode(mockStoreKey))));
        expect(text, isNot(contains(base64.encode(mockStoreIv))));
        expect(text, isNot(contains(mockStoreDownloadSecret)));
        expect(text, contains(redactionMarker));
        expect(text, isNot(contains(_store.tokens.first)));

        // A title the account owned before has no key.
        final plain = _ok(
          await _gateway.getDownload(_pluginId, 'B003'),
          'download plain',
        );
        expect(plain.contentKey, isNull);
        expect(plain.files.first.headers, isEmpty);

        // Not owned: not-entitled, and the plugin did not fault.
        final notOwned = _fails(
          await _gateway.getDownload(_pluginId, 'B005'),
          GatewayErrorCode.notEntitled,
        );
        expect(notOwned.message, 'You do not own this title');
      },
    );

    test('metadata: candidates by confidence', () async {
      final c = _ok(
        await _gateway.lookupMetadata(
          _pluginId,
          const PluginMetadataQuery(title: 'Dracula', authors: ['Bram Stoker']),
        ),
        'lookupMetadata',
      );
      expect(c.map((m) => m.id), ['B001', 'B002']);
      expect(c.first.confidence, closeTo(0.95, 1e-9));
      expect(c[1].confidence, closeTo(0.65, 1e-9));
      expect(c.first.confidence, greaterThan(c[1].confidence));
      expect(c, hasLength(lessThanOrEqualTo(10)));
      for (final m in c) {
        expect(m.confidence, inInclusiveRange(0, 1));
      }
    });

    test('progress: push and pull through ProgressSyncService', () async {
      final library = _Library();
      library.books['L1'] = PluginOwnedBook(
        localBookId: 'L1',
        pluginBookId: 'B003',
        positionSeconds: 120,
        finished: false,
        updatedAt: _t(10),
      );
      final service = ProgressSyncService(
        gateway: _gateway,
        books: library,
        local: library,
        connectivity: _Net(),
        state: InMemoryProgressSyncState(),
      );
      final first = await service.sync(_pluginId);
      expect(
        first.outcome,
        ProgressSyncOutcome.synced,
        reason: '${first.error}',
      );
      expect(first.pushed, 1);
      expect(_store.progress['B003']!.position, 120);
      expect(_store.progress.keys, ['B003'], reason: 'own books only');

      // Another device listened further, later; and a book this library
      // does not have.
      _store
        ..writeProgress('B003', 900, _t(30))
        ..writeProgress('B777', 5, _t(31));
      final second = await service.sync(_pluginId);
      expect(
        second.outcome,
        ProgressSyncOutcome.synced,
        reason: '${second.error}',
      );
      expect(second.applied, 1);
      expect(second.ignoredForeign, 1);
      expect(library.applied, ['L1']);
      expect(library.books['L1']!.positionSeconds, 900);

      // The entry points directly: typed, no issue.
      final all = _ok(await _gateway.pullProgress(_pluginId, null), 'pull');
      expect(all.map((e) => e.bookId).toSet(), {'B003', 'B777'});
      final later = _ok(
        await _gateway.pullProgress(_pluginId, _t(30)),
        'pull since',
      );
      expect(later.map((e) => e.bookId), ['B777']);
      final pushed = _ok(
        await _gateway.pushProgress(_pluginId, [
          PluginProgressEntry(
            bookId: 'B003',
            positionSeconds: 1000,
            finished: true,
            updatedAt: _t(40),
          ),
        ]),
        'push',
      );
      expect(pushed.accepted, 1);
      expect(_store.progress['B003']!.finished, isTrue);
    });

    test(
      'texts: search, paging, download, refresh and the missing format',
      () async {
        final firstResult = await _gateway.searchTexts(
          _pluginId,
          const PluginTextQuery(text: 'a'),
        );
        final first = firstResult.valueOrNull!;
        expect((firstResult as GatewaySuccess).issueCount, 0);
        expect(first.items.map((t) => t.id), ['pg345', 'pg84']);
        expect(first.nextPage, 'p2');
        expect(first.items.first.formats.map((f) => f.format), [
          TextFormat.epub,
          TextFormat.txt,
        ]);
        final secondResult = await _gateway.searchTexts(
          _pluginId,
          const PluginTextQuery(text: 'a'),
          page: first.nextPage,
        );
        expect((secondResult as GatewaySuccess).issueCount, 0);
        final second = secondResult.valueOrNull!;
        expect(second.items.single.id, 'pg1342');
        expect(second.nextPage, isNull);

        final downloadResult = await _gateway.getTextDownload(
          _pluginId,
          'pg345',
          TextFormat.epub,
        );
        expect((downloadResult as GatewaySuccess).issueCount, 0);
        final download = downloadResult.valueOrNull!;
        expect(download.format, TextFormat.epub);
        expect(download.file.sizeBytes, 600000);
        expect(
          download.file.url.toString(),
          'https://cdn.example.org/texts/pg345.epub',
        );
        // The store's link lasts an hour: no refresh yet, and the same object
        // comes back; an hour on, the plugin is asked again.
        expect(download.expiresAt, isNotNull);
        final kept = await _gateway.freshTextDownload(
          _pluginId,
          'pg345',
          TextFormat.epub,
          current: download,
        );
        expect(kept.valueOrNull, same(download));

        // A format the text does not have: not-entitled, not-found.
        final missing = (await _gateway.getTextDownload(
          _pluginId,
          'pg84',
          TextFormat.txt,
        )).errorOrNull!;
        expect(missing.code, GatewayErrorCode.notEntitled);
        expect(missing.reason, 'not-found');
      },
    );

    test('sign-out wipes secure storage and revokes the session', () async {
      expect(await _secure.get(_pluginId, 'accessToken'), isNotNull);
      expect(await _secure.get(_pluginId, 'deviceId'), isNotNull);
      final token = _store.tokens.single;
      final changes = <PluginAccountChange>[];
      final sub = _accounts.changes.listen(changes.add);

      final out = await _accounts.signOut(_pluginId);
      await sub.cancel();
      expect(out.pluginError, isNull, reason: '${out.pluginError}');
      expect(out.complete, isTrue);
      expect(out.snapshot.state, PluginAccountState.signedOut);
      expect(_store.tokens, isEmpty);
      expect(_store.revoked, contains(token));
      expect(await _secure.get(_pluginId, 'accessToken'), isNull);
      expect(
        await _secure.get(_pluginId, 'deviceId'),
        isNull,
        reason: 'the host wiped what the plugin left behind',
      );
      expect(changes, hasLength(1));
      // Plugin storage is kept: it is wiped when the plugin is removed.
      expect(await _kv.get(_pluginId, 'searchCount'), isNotNull);
    });

    group('error paths', () {
      test('too few credits: not-entitled', () async {
        _ok(await _accounts.signIn(_pluginId), 'signIn again');
        expect(
          (await _accounts.account(_pluginId)).state,
          PluginAccountState.signedIn,
        );
        _store.credits = 0;
        final details = _ok(
          await _gateway.getDetails(_pluginId, 'B005'),
          'details',
        );
        final confirmation = SpendConfirmationIssuer().issueAfterUserConfirmed(
          SpendOffer.fromDetails(
            _pluginId,
            details,
            pluginGeneration: _gateway.scheduler.generationOf(_pluginId).number,
          )!,
        );
        final error = _fails(
          await _gateway.acquire(_pluginId, 'B005', 'credit', confirmation),
          GatewayErrorCode.notEntitled,
        );
        expect(error.message, 'Not enough credits');
        expect(_store.charges, hasLength(1), reason: 'nothing charged');
      });

      test('401: auth-required, noted by the account service', () async {
        expect(
          (await _accounts.account(_pluginId)).state,
          PluginAccountState.signedIn,
        );
        _store.revokeSessions();
        final changes = <PluginAccountChange>[];
        final sub = _accounts.changes.listen(changes.add);

        final pulled = await _accounts.observe(
          _pluginId,
          await _gateway.pullProgress(_pluginId, null),
        );
        final error = _fails(pulled, GatewayErrorCode.authRequired);
        expect(error.message, 'The store no longer accepts this session');
        expect(
          (await _accounts.account(_pluginId)).state,
          PluginAccountState.authRequired,
        );
        final refreshed = await _accounts.refresh(_pluginId, force: true);
        _fails(refreshed, GatewayErrorCode.authRequired);
        await sub.cancel();
        expect(changes, hasLength(1), reason: 'noted once per outage');
        expect(_scheduler.suspensionOf(_pluginId), isNull);
      });

      test('429: rate-limited with the store retry-after', () async {
        _store.limitNext('/v1/search', 30);
        final error = _fails(
          await _gateway.search(
            _pluginId,
            const PluginSearchQuery(text: 'mock'),
          ),
          GatewayErrorCode.rateLimited,
        );
        expect(error.retryAfterSeconds, 30);
        expect(error.pluginSuspended, isFalse);
        final early = _fails(
          await _gateway.search(
            _pluginId,
            const PluginSearchQuery(text: 'mock'),
          ),
          GatewayErrorCode.rateLimited,
        );
        expect(early.reason, 'back-off');
        _clockSkew += const Duration(minutes: 5);
        // The plugin logged the slow-down as a warning, not an error.
        final logs = await _logs.query(
          _pluginId,
          levels: {PluginLogLevel.warn},
        );
        expect(
          logs.where((l) => !l.fromHost).map((l) => l.message),
          contains('The store asked us to slow down'),
        );
      });

      test(
        'offline: network offline, passed through, no request made',
        () async {
          _probe.online = false;
          final before = _https.requests.length;
          final error = _fails(
            await _gateway.search(
              _pluginId,
              const PluginSearchQuery(text: 'mock'),
            ),
            GatewayErrorCode.network,
          );
          _probe.online = true;
          expect(error.reason, 'offline');
          expect(_https.requests.length, before);
        },
      );

      test('a store outage: network', () async {
        _store.failNext('/v1/search', 503);
        final error = _fails(
          await _gateway.search(
            _pluginId,
            const PluginSearchQuery(text: 'mock'),
          ),
          GatewayErrorCode.network,
        );
        expect(error.message, 'The store is unavailable');
      });

      test('an unknown id: not-entitled, not-found', () async {
        final error = _fails(
          await _gateway.getDetails(_pluginId, 'B999'),
          GatewayErrorCode.notEntitled,
        );
        expect(error.reason, 'not-found');
      });
    });

    test(
      'no plugin fault and no host-made log entry on the whole journey',
      () async {
        expect(_observer.faults, isEmpty);
        expect(_scheduler.suspensionOf(_pluginId), isNull);
        expect(_issueCounts, isNotEmpty);
        expect(_issueCounts.values.every((n) => n == 0), isTrue);
        final all = await _logs.export(_pluginId);
        // The only host entries are the two downloads the journey makes
        // fail on purpose (add-librivox-debrid task 6.2: a download that
        // cannot be prepared is logged with the plugin's reason).
        expect(
          [
            for (final l in all)
              if (l.fromHost) l.message,
          ],
          [
            'getDownload failed: not-entitled. The plugin said: You do not '
                'own this title',
            startsWith('getTextDownload failed: not-entitled (not-found).'),
          ],
          reason: 'the host noted nothing dropped, cut or refused',
        );
      },
    );
  });

  test('every entry point of every capability is exported and was called', () {
    // A new entry point added to the capability table must be added to the
    // fixture and driven above, or this test names it.
    final missing = <String>[];
    for (final capability in PluginCapability.values) {
      if (!_manifest.capabilities.contains(capability)) {
        missing.add('capability ${capability.wireName} is not declared');
      }
      for (final entry in capability.entryPoints) {
        final exported = RegExp(
          '^async function $entry\\(',
          multiLine: true,
        ).hasMatch(_bundleSource);
        if (!exported) missing.add('$entry is not an exported async function');
        if (!_observer.started.contains(entry)) {
          missing.add('$entry was never called by the conformance test');
        }
      }
    }
    expect(missing, isEmpty, reason: missing.join('; '));
  });

  test('details with an off-allowlist sample and a negative size keep the '
      'rest, drop only those two fields and fault nothing', () async {
    _store.detailOverrides['B002'] = {
      'sampleUrl': 'https://evil.example/samples/B002.mp3',
      'sizeBytes': -5,
    };
    addTearDown(() => _store.detailOverrides.remove('B002'));
    final faultsBefore = _observer.faults.length;

    final result = await _gateway.getDetails(_pluginId, 'B002');
    expect(result, isA<GatewaySuccess<PluginBookDetails>>(), reason: '$result');
    final success = result as GatewaySuccess<PluginBookDetails>;
    final d = success.value;
    expect(success.issueCount, 2, reason: 'exactly the sample and the size');
    expect(d.id, 'B002');
    expect(d.item.title, 'Dracula Dramatized');
    expect(d.description, 'Dracula Dramatized, read aloud.');
    expect(d.chapters, hasLength(3));
    expect(d.acquireMethods, [AcquireMethod.credit]);
    expect(d.sampleUrl, isNull);
    expect(d.sizeBytes, isNull);

    expect(_observer.faults, hasLength(faultsBefore));
    expect(_scheduler.suspensionOf(_pluginId), isNull);
    final logs = await _logs.export(_pluginId);
    final dropped = logs.where(
      (l) => l.fromHost && l.message.startsWith('getDetails result'),
    );
    expect(dropped, hasLength(1));
    expect(dropped.single.message, contains('2 item(s) or field(s)'));
    final text = '${dropped.single.message} ${dropped.single.fieldsJson}';
    expect(text, contains('sampleUrl'));
    expect(text, contains('sizeBytes'));
    expect(text, isNot(contains('evil.example')));
  });
}
