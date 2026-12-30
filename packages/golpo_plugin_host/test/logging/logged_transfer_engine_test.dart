// Entries of audiobook and text files (log-plugin-requests design D1, D3):
// the app's Dart engine against a real TLS server, and what the platform
// engines report, as they word it.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _id = 'org.example.debrid';
const _link =
    'https://cdn.example.org/dl/Sentinel77/a.mp3?token=Sentinel78&n=1';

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

/// An engine that does what the test says.
base class _Engine implements TransferEngine {
  final controller = StreamController<TransferEvent>.broadcast(sync: true);
  final calls = <String>[];
  Object? refuses;

  @override
  Stream<TransferEvent> get events => controller.stream;

  @override
  Future<void> start(TransferRequest request) async {
    calls.add('start ${request.id}');
    if (refuses case final error?) throw error;
  }

  @override
  Future<void> pause(String id) async => calls.add('pause $id');

  @override
  Future<void> cancel(String id) async => calls.add('cancel $id');

  Future<void> close() => controller.close();
}

final class _Ahead extends _Engine implements QueueAheadEngine {
  @override
  void handOver(List<TransferRequest> requests) =>
      calls.add('handOver ${requests.length}');

  @override
  Future<void> release(String entryId) async => calls.add('release $entryId');
}

final class _Recovery implements TransferRecoverySource {
  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async => const [
    RecoveredFinished('e1', 0, bytes: 1000),
    RecoveredFinished('gone', 0, bytes: 1000),
    RecoveredRunning('e1', 1),
  ];

  @override
  Future<void> acknowledge(String id) async {}
}

void main() {
  late Directory dir;
  late LibraryDatabase db;
  late PluginLogStore logs;
  late PluginRequestLog requests;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('golpo-transfer-log-');
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    logs = PluginLogStore(
      db,
      secrets: InMemorySecretRegistry(),
      clock: FakeClock(),
    );
    await logs.detail.turnOn(_id);
    requests = PluginRequestLog(logs);
    addTearDown(() async {
      await logs.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });
  });

  TransferRequest file({
    String url = _link,
    int ordinal = 0,
    int offset = 0,
    bool isText = false,
    List<String> allow = const ['cdn.example.org', 'api.example.org'],
  }) => TransferRequest(
    entryId: 'e1',
    ordinal: ordinal,
    url: Uri.parse(url),
    partFile: '${dir.path}/$ordinal.part',
    expectedBytes: 1000,
    allowlist: DomainAllowlist.parse(allow),
    offset: offset,
    pluginId: _id,
    isText: isText,
  );

  Future<List<StoredPluginLog>> entries() async =>
      (await logs.query(_id, requests: true)).reversed.toList();

  Future<PluginRequestInfo> only() async {
    final entry = (await entries()).single;
    expect(
      '${entry.message}${entry.fieldsJson}',
      isNot(anyOf(contains('Sentinel'), contains('/dl/'))),
    );
    return PluginRequestInfo.of(entry)!;
  }

  group('the Dart engine', () {
    late HttpsHarness h;
    setUpAll(trustTestCaInThisProcess);
    setUp(() async => h = await HttpsHarness.start());
    tearDown(() => h.close());

    Future<TransferEvent> run(TransferRequest request) async {
      final inner = HttpRangeEngine(
        policy: SecureTransferPolicy(
          resolver: h.resolver,
          connector: h.connector,
        ),
      );
      final engine = LoggedTransferEngine(inner, requests);
      final end = engine.events.firstWhere((e) => e is! TransferProgress);
      await engine.start(request);
      final event = await end;
      await inner.close();
      await engine.close();
      return event;
    }

    test('a complete file', () async {
      h.ok('https://cdn.example.org/dl/Sentinel77/a.mp3', 'x' * 1000);
      expect(await run(file()), isA<TransferCompleted>());
      final info = await only();
      expect(info.purpose, RequestPurpose.download);
      expect(info.url, 'https://cdn.example.org/….mp3');
      expect(info.params, 'n, token');
      expect(info.received, 1000);
      expect(info.duration, isNotNull);
      expect(info.failed, isFalse);
      expect(info.isDetailed, isFalse);
      expect(
        (await entries()).single.message,
        startsWith(
          'Audiobook file 1: GET https://cdn.example.org/….mp3 '
          '(parameters: n, token), 1,000 bytes, ',
        ),
      );
    });

    test('a status instead of the file', () async {
      h.on('https://cdn.example.org/dl/Sentinel77/a.mp3', (r) {
        r.response.statusCode = 403;
        return r.response.close();
      });
      expect(await run(file(isText: true)), isA<TransferFailed>());
      final info = await only();
      expect(info.purpose, RequestPurpose.text);
      expect(info.status, 403);
      expect(info.stage, RequestStage.reading);
      expect(info.detail, contains('no longer accepts the link'));
    });

    test('a redirect to a host that is not in the manifest', () async {
      h.redirect(
        'https://cdn.example.org/dl/Sentinel77/a.mp3',
        'https://evil.example.net/Sentinel77',
      );
      await run(file());
      final info = await only();
      expect(info.stage, RequestStage.refused);
      expect(info.cause, RequestCause.hostNotInManifest);
      expect(info.detail, startsWith('The server redirects to a host'));
    });

    test('a link whose own host is not in the manifest', () async {
      await run(file(allow: const ['api.example.org']));
      final info = await only();
      expect(info.stage!.nothingSent, isTrue);
      expect(
        info.detail,
        'cdn.example.org is missing from permissions.network. '
        'To let the plugin contact it, turn on "Allow any website" on its page',
      );
      expect(h.resolver.lookups, isEmpty);
    });
  });

  group('what an engine reports', () {
    // The fixed texts of RangeTransfer.kt, ResponseRules.swift,
    // BackgroundTransferEngine.swift and http_range_engine.dart.
    for (final (kind, detail, stage, cause) in [
      (
        TransferFailureKind.network,
        'name lookup failed (UnknownHostException)',
        RequestStage.lookup,
        'dns-failed',
      ),
      (
        TransferFailureKind.network,
        'name lookup failed (EAI 8)',
        RequestStage.lookup,
        'dns-failed',
      ),
      (
        TransferFailureKind.network,
        'connection failed (ConnectException)',
        RequestStage.connect,
        'connect-failed',
      ),
      (
        TransferFailureKind.unsafeLink,
        'secure connection failed (SSLHandshakeException)',
        RequestStage.tls,
        'tls-failed',
      ),
      (
        TransferFailureKind.network,
        'connection stalled',
        RequestStage.reading,
        'timeout',
      ),
      (
        TransferFailureKind.network,
        'connection dropped',
        RequestStage.reading,
        'connection-lost',
      ),
      (
        TransferFailureKind.network,
        'body ended early',
        RequestStage.reading,
        'connection-lost',
      ),
      (
        TransferFailureKind.unsafeLink,
        "a host not on the plugin's allowlist",
        RequestStage.refused,
        'host-not-in-manifest',
      ),
      (
        TransferFailureKind.unsafeLink,
        'the host resolved to a private address',
        RequestStage.lookup,
        'address-not-allowed',
      ),
      (
        TransferFailureKind.unknown,
        'too many redirects',
        RequestStage.refused,
        'too-many-redirects',
      ),
      (
        TransferFailureKind.tooMuchData,
        'aborted at byte 1001 of a file',
        RequestStage.size,
        'response-too-large',
      ),
      (
        TransferFailureKind.storageFull,
        null,
        RequestStage.reading,
        'storage-full',
      ),
      (
        TransferFailureKind.server,
        'HTTP 503',
        RequestStage.reading,
        'unexpected-status',
      ),
      (
        TransferFailureKind.unknown,
        'the transfer engine failed (x: y)',
        RequestStage.refused,
        'engine-failed',
      ),
      (
        TransferFailureKind.unknown,
        'https://x.example/Sentinel77',
        RequestStage.reading,
        'unknown',
      ),
      (
        TransferFailureKind.network,
        'Sentinel77 /dl/ gone',
        RequestStage.waiting,
        'connection-lost',
      ),
      (
        TransferFailureKind.linkRejected,
        'HTTP 403 Sentinel77',
        RequestStage.reading,
        'unexpected-status',
      ),
    ]) {
      test('$kind "$detail"', () async {
        final inner = _Engine();
        final engine = LoggedTransferEngine(inner, requests);
        await engine.start(file());
        inner.controller.add(TransferFailed('e1/0', kind, detail: detail));
        final info = await only();
        expect(info.stage, stage);
        expect(info.cause, cause);
        expect(info.detail, isNotEmpty);
        expect(info.failed, isTrue);
      });
    }

    test('only the bytes of this transfer count', () async {
      final inner = _Engine();
      final engine = LoggedTransferEngine(inner, requests);
      await engine.start(file(offset: 400));
      inner.controller
        ..add(const TransferProgress('e1/0', bytesDone: 600))
        ..add(const TransferRestarted('e1/0'))
        ..add(const TransferProgress('e1/0', bytesDone: 500))
        ..add(const TransferCompleted('e1/0', bytes: 1000));
      expect((await only()).received, 200 + 1000);
    });
  });

  test(
    'a stopped transfer did not fail, and calls go straight through',
    () async {
      final inner = _Engine();
      final engine = LoggedTransferEngine(inner, requests);
      expect(engine, isNot(isA<QueueAheadEngine>()));
      expect(engine.events, inner.events);
      await engine.start(file());
      await engine.pause('e1/0');
      await engine.start(file(ordinal: 1));
      await engine.cancel('e1/1');
      await engine.cancel('unknown/0');
      expect(inner.calls, [
        'start e1/0',
        'pause e1/0',
        'start e1/1',
        'cancel e1/1',
        'cancel unknown/0',
      ]);
      final all = await entries();
      expect(all, hasLength(2));
      for (final e in all) {
        expect(PluginRequestInfo.of(e)!.stage, RequestStage.cancelled);
        expect(PluginRequestInfo.of(e)!.failed, isFalse);
      }
    },
  );

  test('each file has its entry; one file that fails again and again has '
      'one', () async {
    final inner = _Engine();
    final engine = LoggedTransferEngine(inner, requests);
    for (final ordinal in [0, 1, 1, 1, 2]) {
      await engine.start(file(ordinal: ordinal));
      inner.controller.add(
        TransferFailed(
          'e1/$ordinal',
          TransferFailureKind.linkRejected,
          detail: 'HTTP 403',
        ),
      );
    }
    final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
    expect([for (final i in all) (i.file, i.count)], [(1, 1), (2, 3), (3, 1)]);
  });

  test('a start the engine refuses is the same error and no entry', () async {
    final inner = _Engine()..refuses = StateError('closed');
    final engine = LoggedTransferEngine(inner, requests);
    await expectLater(engine.start(file()), throwsStateError);
    await engine.pause('e1/0');
    expect(await entries(), isEmpty);
  });

  test('a file the platform began by itself has no duration', () async {
    final inner = _Ahead();
    final engine = LoggedTransferEngine(inner, requests);
    expect(engine, isA<QueueAheadEngine>());
    (engine as QueueAheadEngine).handOver([file()]);
    await engine.start(file());
    inner.controller.add(const TransferCompleted('e1/0', bytes: 1000));
    final info = await only();
    expect(info.duration, isNull);
    expect(info.received, 1000);
    expect((await entries()).single.fields, isNot(contains('ms')));
    await (engine as QueueAheadEngine).release('e1');
    expect(inner.calls, ['handOver 1', 'start e1/0', 'release e1']);
  });

  test('what happened while the app was away', () async {
    final recovery = LoggedTransferRecovery(
      _Recovery(),
      requests,
      (id) async => id == 'e1' ? (pluginId: _id, isText: false) : null,
    );
    expect(await recovery.recoveredTransfers(), hasLength(3));
    recovery.failedWhileAway('e1/1', TransferFailureKind.server, 'HTTP 500');
    await pumpEventQueue();
    final all = [for (final e in await entries()) PluginRequestInfo.of(e)!];
    expect(all, hasLength(2));
    expect(all.first.received, 1000);
    expect(all.first.failed, isFalse);
    expect(all.first.detail, contains('while Golpo was not running'));
    expect(all.last.status, 500);
    expect(all.last.failed, isTrue);
    expect({for (final i in all) i.url}, {'…'});
    expect([for (final i in all) i.file], [1, 2]);
  });
}
