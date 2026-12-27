// The iOS transfer engine's Dart side against a fake method channel and a
// fake event stream (task 3.17 of add-search-and-downloads): the request
// and what is refused before the platform is asked, the event and failure
// mapping, the relaunch reports (finished, failed and still running while
// the app was not there) through the real `DownloadReconciler` over an
// in-memory store, a container path that changed between launches, the
// shared security vectors through the engine, the flag, the Xcode project
// membership of the Swift sources and `Info.plist`; and, on a Mac with
// `swiftc`, the Swift rules themselves against the same vectors
// (`ios/RunnerTests/TransferRules/run.sh`, no simulator). What the
// background session, the relaunch and the native network code do on an
// iPhone is the owner's check (device checklist in the task report).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/transfer_engine_selection.dart';
import 'package:golpo/platform/downloads/ios_transfer_engine.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:path/path.dart' as p;

const _channel = MethodChannel(nativeDownloadsChannelName);

/// path_provider's spelling of the support directory on a device.
const _container =
    '/var/mobile/Containers/Data/Application/0A1B2C3D-0000-4000-8000-000000000001';
const _root = '$_container/Library/Application Support/Downloads';

/// The same app after an update: another container.
const _newContainer =
    '/var/mobile/Containers/Data/Application/0A1B2C3D-0000-4000-8000-000000000002';

final _paths = DownloadPaths(_root);
final _allowlist = DomainAllowlist.parse(const [
  'librivox.org',
  '*.archive.org',
]);

TransferRequest _request({
  String entryId = 'entry-1',
  int ordinal = 0,
  String url = 'https://LibriVox.org./b/dracula.mp3',
  String? partFile,
  int expectedBytes = 1000,
  Map<String, String> headers = const {'authorization': 'Bearer t'},
  String? etag = '"v1"',
  int offset = 0,
  int? maxBytesWhenUnknown,
  DomainAllowlist? allowlist,
}) => TransferRequest(
  entryId: entryId,
  ordinal: ordinal,
  url: Uri.parse(url),
  partFile: partFile ?? _paths.partFile(entryId, ordinal),
  expectedBytes: expectedBytes,
  allowlist: allowlist ?? _allowlist,
  headers: headers,
  etag: etag,
  offset: offset,
  maxBytesWhenUnknown: maxBytesWhenUnknown,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  late Future<Object?> Function(MethodCall) answer;
  late StreamController<Object?> platform;
  late List<TransferEvent> events;
  late IosTransferEngine engine;
  late bool unmetered;

  IosTransferEngine build({DownloadPaths? paths}) {
    final e = IosTransferEngine(
      paths: paths ?? _paths,
      unmeteredOnly: (_) async => unmetered,
      titleOf: (id) async => id == 'entry-1' ? 'Dracula' : null,
      platformEvents: platform.stream,
    );
    e.events.listen(events.add);
    return e;
  }

  setUp(() {
    calls.clear();
    events = [];
    unmetered = true;
    answer = (_) async => null;
    platform = StreamController<Object?>.broadcast(sync: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          calls.add(call);
          return answer(call);
        });
    engine = build();
  });

  tearDown(() async {
    await engine.close();
    await platform.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Starts [request] and expects it refused before any platform call.
  Future<TransferFailed> refusedUpFront(TransferRequest request) async {
    await engine.start(request);
    await settle();
    expect(calls, isEmpty, reason: 'the platform is never asked');
    expect(engine.running, isEmpty);
    return events.single as TransferFailed;
  }

  group('start', () {
    test('uses the same channel names as Android', () {
      expect(nativeDownloadsChannelName, 'me.nafiulis.golpo/downloads');
      expect(nativeDownloadsEventsName, 'me.nafiulis.golpo/downloads/events');
    });

    test('a secret-bearing file sends only its narrowed allowlist (the '
        'engine checks every hop against it)', () async {
      const url = 'https://nexus-1.weur.tb-cdn.st/dl/f1.mp3?token=TEST-KEY';
      final narrowed = DomainAllowlist.parse(const [
        'archive.org',
        '*.archive.org',
        'api.torbox.app',
        '*.energycdn.com',
        '*.weur.tb-cdn.st',
      ]).narrowedToDomainOf(Uri.parse(url));
      await engine.start(_request(url: url, allowlist: narrowed));
      final args = calls.single.arguments as Map;
      expect(args['allowlist'], ['*.weur.tb-cdn.st']);
    });

    test('sends the validated request with the checked host', () async {
      await engine.start(_request(offset: 400));
      final call = calls.single;
      expect(call.method, 'start');
      expect(call.arguments, {
        'id': 'entry-1/0',
        'entryId': 'entry-1',
        'ordinal': 0,
        'url': 'https://librivox.org/b/dracula.mp3',
        'partFile': '$_root/entry-1/0.part',
        'expectedBytes': 1000,
        'maxBytesWhenUnknown': null,
        'offset': 400,
        'headers': {'authorization': 'Bearer t'},
        'etag': '"v1"',
        'lastModified': null,
        'allowlist': ['librivox.org', '*.archive.org'],
        'title': 'Dracula',
        'unmeteredOnly': true,
      });
      expect(engine.running, {'entry-1/0'});
    });

    test('"Download now on cellular" lifts the network constraint', () async {
      unmetered = false;
      await engine.start(_request());
      expect((calls.single.arguments as Map)['unmeteredOnly'], isFalse);
    });

    test('a failing constraint answer is the safe one', () async {
      await engine.close();
      engine = IosTransferEngine(
        paths: _paths,
        unmeteredOnly: (_) => Future.error(StateError('db gone')),
        platformEvents: platform.stream,
      );
      await engine.start(_request());
      expect((calls.single.arguments as Map)['unmeteredOnly'], isTrue);
      expect((calls.single.arguments as Map)['title'], '');
    });

    test('a second start of a running id is a StateError', () async {
      await engine.start(_request());
      expect(() => engine.start(_request()), throwsStateError);
      expect(calls, hasLength(1));
    });

    test('a closed engine refuses to start', () async {
      await engine.close();
      expect(() => engine.start(_request()), throwsStateError);
    });

    for (final (name, url) in const [
      ('plain http', 'http://librivox.org/a.mp3'),
      ('a host off the allowlist', 'https://evil.example/a.mp3'),
      ('a suffix trick', 'https://evillibrivox.org/a.mp3'),
      ('a deeper name under a wildcard', 'https://a.b.archive.org/a.mp3'),
      ('an IP literal', 'https://93.184.216.34/a.mp3'),
      ('an IPv6 literal', 'https://[2001:db8::1]/a.mp3'),
      ('another port', 'https://librivox.org:8443/a.mp3'),
      ('userinfo', 'https://u:p@librivox.org/a.mp3'),
    ]) {
      test('$name is blocked by policy before the platform is asked', () async {
        final started = engine.start(_request(url: url));
        expect(events, isEmpty, reason: 'results arrive after start returns');
        await started;
        await settle();
        expect(calls, isEmpty);
        final failed = events.single as TransferFailed;
        expect(failed.kind, TransferFailureKind.unsafeLink);
        expect(failed.detail, isNot(contains('librivox')));
      });
    }

    for (final (name, path) in const [
      ('another ordinal', '$_root/entry-1/1.part'),
      ('another entry', '$_root/entry-2/0.part'),
      (
        'a path outside',
        '$_container/Library/Application Support/golpo_library.sqlite',
      ),
      ('a traversal', '$_root/entry-1/../../golpo_library.sqlite'),
      (
        'the container of an earlier launch',
        '$_newContainer/Library/Application Support/Downloads/entry-1/0.part',
      ),
    ]) {
      test('a part file at $name is refused without a platform call', () async {
        final failed = await refusedUpFront(_request(partFile: path));
        expect(failed.kind, TransferFailureKind.unknown);
        expect(failed.detail, contains('not inside the downloads directory'));
      });
    }

    test('a hostile entry id is refused without a platform call', () async {
      final failed = await refusedUpFront(
        _request(entryId: '..', partFile: '$_root/../0.part'),
      );
      expect(failed.kind, TransferFailureKind.unknown);
    });

    for (final (name, request, reason) in [
      (
        'a forbidden Range header',
        _request(headers: const {'Range': 'bytes=0-'}),
        'forbidden header',
      ),
      (
        'a proxy header',
        _request(headers: const {'proxy-authorization': 'x'}),
        'forbidden header',
      ),
      (
        'a header named twice',
        _request(headers: const {'X-Key': 'a', 'x-key': 'b'}),
        'duplicate header',
      ),
      (
        'too many headers',
        _request(
          headers: {
            for (var i = 0; i <= ContractLimits.maxDownloadHeaders; i++)
              'x-h$i': 'v',
          },
        ),
        'too many headers',
      ),
      (
        'a negative size',
        _request(expectedBytes: -1),
        'expectedBytes out of range',
      ),
      (
        'a size over the limit',
        _request(expectedBytes: DownloadLimits.maxFileBytes + 1),
        'expectedBytes out of range',
      ),
      (
        'an unknown-size cap with a known size',
        _request(maxBytesWhenUnknown: 10),
        'maxBytesWhenUnknown out of range',
      ),
      (
        'an unknown-size cap over the limit',
        _request(
          expectedBytes: 0,
          maxBytesWhenUnknown: DownloadLimits.maxUnknownSizeBytes + 1,
        ),
        'maxBytesWhenUnknown out of range',
      ),
      ('an offset past the end', _request(offset: 1001), 'offset out of range'),
    ]) {
      test('$name is refused without a platform call', () async {
        final failed = await refusedUpFront(request);
        expect(failed.kind, TransferFailureKind.unknown);
        expect(
          failed.detail,
          'the transfer engine would refuse the request: $reason',
        );
      });
    }

    test('an unknown size within the cap is sent', () async {
      await engine.start(
        _request(
          expectedBytes: 0,
          maxBytesWhenUnknown: DownloadLimits.maxUnknownSizeBytes,
        ),
      );
      expect(
        (calls.single.arguments as Map)['maxBytesWhenUnknown'],
        DownloadLimits.maxUnknownSizeBytes,
      );
    });

    test('the platform refusing the input fails the transfer', () async {
      answer = (_) async => throw PlatformException(
        code: 'invalid',
        message: 'part file is outside the downloads directory',
      );
      await engine.start(_request());
      final failed = events.single as TransferFailed;
      expect(failed.kind, TransferFailureKind.unknown);
      expect(
        failed.detail,
        'the transfer engine refused the request: '
        'part file is outside the downloads directory',
      );
      expect(engine.running, isEmpty);
    });

    test('another platform error names its code', () async {
      answer = (_) async => throw PlatformException(code: 'failed');
      await engine.start(_request());
      expect(
        (events.single as TransferFailed).detail,
        'the transfer engine failed (failed: null)',
      );
    });

    test('a missing platform side fails the transfer, never throws', () async {
      answer = (_) async => throw MissingPluginException();
      await engine.start(_request());
      final failed = events.single as TransferFailed;
      expect(failed.kind, TransferFailureKind.unknown);
      expect(failed.detail, 'no transfer engine');
    });

    test(
      'a pause while the start is prepared keeps it off the platform',
      () async {
        final title = Completer<String?>();
        await engine.close();
        engine = IosTransferEngine(
          paths: _paths,
          unmeteredOnly: (_) async => true,
          titleOf: (_) => title.future,
          platformEvents: platform.stream,
        );
        final started = engine.start(_request());
        await engine.pause('entry-1/0');
        title.complete('Dracula');
        await started;
        expect(calls.map((c) => c.method), ['pause']);
      },
    );
  });

  group('events', () {
    setUp(() async {
      await engine.start(_request());
    });

    test('progress, restart and completion map to the core events', () {
      platform
        ..add({
          'id': 'entry-1/0',
          'type': 'progress',
          'bytesDone': 400,
          'etag': '"v1"',
        })
        ..add({'id': 'entry-1/0', 'type': 'restarted'})
        ..add({'id': 'entry-1/0', 'type': 'completed', 'bytes': 1000});
      expect(events, hasLength(3));
      final progress = events[0] as TransferProgress;
      expect(progress.id, 'entry-1/0');
      expect(progress.bytesDone, 400);
      expect(progress.etag, '"v1"');
      expect(progress.lastModified, isNull);
      expect(events[1], isA<TransferRestarted>());
      expect((events[2] as TransferCompleted).bytes, 1000);
      expect(engine.running, isEmpty, reason: 'may be started again');
    });

    for (final kind in TransferFailureKind.values) {
      test('a ${kind.name} failure maps to the same typed failure', () {
        platform.add({
          'id': 'entry-1/0',
          'type': 'failed',
          'kind': kind.name,
          'detail': 'HTTP 503',
        });
        final failed = events.single as TransferFailed;
        expect(failed.kind, kind);
        expect(failed.detail, 'HTTP 503');
        expect(engine.running, isEmpty);
      });
    }

    for (final detail in const [
      'the host resolved to a private address',
      'connected to a loopback address',
      'descriptor headers were sent to another host',
      'a redirect the engine could not check',
    ]) {
      test('the policy refusal "$detail" stays distinct from a network '
          'error', () {
        platform.add({
          'id': 'entry-1/0',
          'type': 'failed',
          'kind': 'unsafeLink',
          'detail': detail,
        });
        final failed = events.single as TransferFailed;
        expect(transferFailureCode(failed.kind), 'unsafe-link');
        expect(failed.detail, detail);
        expect(transferFailureCode(TransferFailureKind.network), 'network');
      });
    }

    test('an engine-internal failure keeps its specific detail', () {
      platform.add({
        'id': 'entry-1/0',
        'type': 'failed',
        'kind': 'unknown',
        'detail': 'part file error (NSCocoaErrorDomain 513)',
      });
      final failed = events.single as TransferFailed;
      expect(failed.kind, TransferFailureKind.unknown);
      expect(failed.detail, 'part file error (NSCocoaErrorDomain 513)');
    });

    test('an unknown failure kind is unknown', () {
      platform.add({'id': 'entry-1/0', 'type': 'failed', 'kind': 'weird'});
      expect(
        (events.single as TransferFailed).kind,
        TransferFailureKind.unknown,
      );
    });

    test('malformed events and events of other ids are dropped', () {
      platform
        ..add('not a map')
        ..add({'type': 'progress', 'bytesDone': 1})
        ..add({'id': 'entry-2/0', 'type': 'completed', 'bytes': 1})
        ..add({'id': 'entry-1/0', 'type': 'progress', 'bytesDone': '1'})
        ..add({'id': 'entry-1/0', 'type': 'progress', 'bytesDone': -1})
        ..add({'id': 'entry-1/0', 'type': 'completed'})
        ..add({'id': 'entry-1/0', 'type': 'nonsense'});
      expect(events, isEmpty);
      expect(engine.running, {'entry-1/0'});
    });

    test('an event channel error is logged, never thrown', () {
      platform.addError(StateError('engine gone'));
      expect(events, isEmpty);
      expect(engine.running, {'entry-1/0'});
    });

    test('no event follows a pause, and the platform is told', () async {
      await engine.pause('entry-1/0');
      platform
        ..add({'id': 'entry-1/0', 'type': 'progress', 'bytesDone': 5})
        ..add({'id': 'entry-1/0', 'type': 'completed', 'bytes': 1000});
      expect(events, isEmpty);
      expect(calls.last.method, 'pause');
      expect(calls.last.arguments, {'id': 'entry-1/0'});
    });

    test('resume after a pause is a new start from the given offset', () async {
      await engine.pause('entry-1/0');
      await engine.start(_request(offset: 400));
      expect(calls.map((c) => c.method), ['start', 'pause', 'start']);
      expect((calls.last.arguments as Map)['offset'], 400);
      expect(engine.running, {'entry-1/0'});
    });

    test(
      'no event follows a cancel, and the platform deletes the part',
      () async {
        await engine.cancel('entry-1/0');
        platform.add({'id': 'entry-1/0', 'type': 'failed', 'kind': 'network'});
        expect(events, isEmpty);
        expect(calls.last.method, 'cancel');
        expect(calls.last.arguments, {'id': 'entry-1/0'});
      },
    );

    test('pause and cancel of unknown ids are ignored', () async {
      await engine.pause('entry-9/0');
      await engine.cancel('entry-9/0');
      expect(calls.map((c) => c.method), ['start']);
    });

    test('a failing pause is logged, never thrown', () async {
      answer = (_) async => throw PlatformException(code: 'failed');
      await engine.pause('entry-1/0');
      expect(engine.running, isEmpty);
    });
  });

  group('recovery', () {
    test('running and finished transfers are reported; a failed one is '
        'acknowledged, not reported; the rest is dropped', () async {
      answer = (call) async => call.method == 'recovered'
          ? [
              {'id': 'entry-1/0', 'state': 'running'},
              {'id': 'entry-1/1', 'state': 'finished', 'bytes': 1000},
              {'id': 'entry-1/2', 'state': 'finished'},
              {
                'id': 'entry-1/3',
                'state': 'failed',
                'kind': 'network',
                'detail': 'the user force-quit the app',
              },
              {'id': '../x/1', 'state': 'failed', 'kind': 'network'},
              {'id': '../x/1', 'state': 'running'},
              {'id': 'entry-1/04', 'state': 'running'},
              'junk',
            ]
          : null;
      final away = <Object?>[];
      engine.onFailedWhileAway = (id, kind, detail) =>
          away.add((id, kind, detail));
      final recovered = await engine.recoveredTransfers();
      expect(away, [
        (
          'entry-1/3',
          TransferFailureKind.network,
          'the user force-quit the app',
        ),
      ]);
      expect(recovered, hasLength(2));
      expect(recovered[0], isA<RecoveredRunning>());
      expect(recovered[0].id, 'entry-1/0');
      final finished = recovered[1] as RecoveredFinished;
      expect(finished.id, 'entry-1/1');
      expect(finished.bytes, 1000);
      expect(calls.map((c) => '${c.method} ${c.arguments}'), [
        'recovered null',
        'acknowledge {id: entry-1/3}',
      ]);
    });

    test('a failing platform reports nothing', () async {
      answer = (_) async => throw PlatformException(code: 'failed');
      expect(await engine.recoveredTransfers(), isEmpty);
    });

    test('acknowledge passes valid ids only', () async {
      await engine.acknowledge('entry-1/0');
      await engine.acknowledge('../etc/0');
      expect(calls.single.method, 'acknowledge');
      expect(calls.single.arguments, {'id': 'entry-1/0'});
    });
  });

  group('relaunch reconciliation', () {
    late LibraryDatabase db;
    late DriftDownloadStore store;
    late Directory dir;
    late DownloadPaths paths;
    late Set<String> acknowledged;
    late List<Map<String, Object?>> native;

    setUp(() async {
      db = LibraryDatabase(NativeDatabase.memory());
      store = DriftDownloadStore(db, clock: const SystemClock());
      dir = await Directory.systemTemp.createTemp('srd317');
      paths = DownloadPaths(p.join(dir.path, 'container-1', 'Downloads'));
      acknowledged = {};
      native = [];
      answer = (call) async {
        if (call.method == 'recovered') return native;
        if (call.method == 'acknowledge') {
          acknowledged.add((call.arguments as Map)['id'] as String);
        }
        return null;
      };
      await engine.close();
      engine = build(paths: paths);
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<void> transferring(
      String id, {
      required int partBytes,
      DownloadPaths? at,
    }) async {
      await store.enqueue(
        id: id,
        kind: DownloadKind.audiobook,
        bookId: 'book-$id',
        pluginId: 'p',
        itemId: 'i-$id',
        title: 'Dracula',
        files: const [NewDownloadFile(sizeBytes: 1000, mimeType: 'audio/mpeg')],
      );
      await store.update(
        id,
        entry: const DownloadEntryPatch(state: DownloadEntryState.active),
        files: const [
          DownloadFilePatch(
            0,
            state: DownloadFileState.transferring,
            attempts: 1,
          ),
        ],
      );
      final part = File((at ?? paths).partFile(id, 0));
      await part.create(recursive: true);
      await part.writeAsBytes(List.filled(partBytes, 7));
    }

    DownloadReconciler reconciler({DownloadPaths? at}) => DownloadReconciler(
      store: store,
      paths: at ?? paths,
      fileSystem: const IoImportFileSystem(),
      recovery: engine,
    );

    test('finished while the app was dead: adopted for verification exactly '
        'once, then acknowledged', () async {
      await transferring('a', partBytes: 1000);
      native.add({'id': 'a/0', 'state': 'finished', 'bytes': 1000});
      final report = await reconciler().reconcile();
      expect(report.adopted, ['a/0']);
      final file = (await store.files('a')).single;
      expect(file.state, DownloadFileState.downloaded);
      expect(acknowledged, {'a/0'});
      // A death before the acknowledgement reached the platform: reported
      // again, and the file is not adopted a second time.
      final again = await reconciler().reconcile();
      expect(again.adopted, isEmpty);
      expect(
        (await store.files('a')).single.state,
        DownloadFileState.downloaded,
      );
    });

    test('failed while the app was dead: its reason is acknowledged, the file '
        'resumes from the part file', () async {
      await transferring('f', partBytes: 300);
      native.add({
        'id': 'f/0',
        'state': 'failed',
        'kind': 'linkRejected',
        'detail': 'HTTP 403',
      });
      final report = await reconciler().reconcile();
      expect(acknowledged, {'f/0'});
      expect(report.adopted, isEmpty);
      expect(report.resumed, ['f/0']);
      final file = (await store.files('f')).single;
      expect(file.state, DownloadFileState.pending);
      expect(file.bytesDone, 300);
    });

    test('still running: stopped first (acknowledged), resumed from the part '
        'file, never started twice', () async {
      await transferring('b', partBytes: 400);
      native.add({'id': 'b/0', 'state': 'running'});
      final report = await reconciler().reconcile();
      expect(acknowledged, {'b/0'});
      expect(report.resumed, ['b/0']);
      final file = (await store.files('b')).single;
      expect(file.state, DownloadFileState.pending);
      expect(file.bytesDone, 400);
      expect(calls.where((c) => c.method == 'start'), isEmpty);
    });

    test('gone while the app was dead: resumed from the part file', () async {
      await transferring('c', partBytes: 250);
      final report = await reconciler().reconcile();
      expect(report.adopted, isEmpty);
      expect(report.resumed, ['c/0']);
      expect((await store.files('c')).single.bytesDone, 250);
    });

    test('a finished report whose part file is short is not adopted', () async {
      await transferring('d', partBytes: 10);
      native.add({'id': 'd/0', 'state': 'finished', 'bytes': 1000});
      final report = await reconciler().reconcile();
      expect(report.adopted, isEmpty);
      expect((await store.files('d')).single.state, DownloadFileState.pending);
    });

    test('the container path changed between launches: reports carry ids, '
        'not paths, so the file is found in the new container and the next '
        'start names the new path', () async {
      final moved = DownloadPaths(p.join(dir.path, 'container-2', 'Downloads'));
      // The update moved the app's data; the store keeps no absolute path.
      await transferring('m', partBytes: 1000, at: moved);
      native.add({'id': 'm/0', 'state': 'finished', 'bytes': 1000});
      await engine.close();
      engine = build(paths: moved);
      final report = await reconciler(at: moved).reconcile();
      expect(report.adopted, ['m/0']);
      expect(acknowledged, {'m/0'});
      // A start with the old container's path is refused up front; the new
      // one reaches the platform.
      calls.clear();
      await engine.start(
        _request(entryId: 'm', partFile: paths.partFile('m', 0)),
      );
      await settle();
      expect(calls, isEmpty);
      await engine.start(
        _request(entryId: 'm', partFile: moved.partFile('m', 0)),
      );
      expect(
        (calls.single.arguments as Map)['partFile'],
        moved.partFile('m', 0),
      );
    });
  });

  group('shared security vectors through the engine', () {
    final vectors = jsonDecode(
      File('test/platform/downloads/fixtures/transfer_security_vectors.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;
    final cases = [
      for (final (patterns, urls) in const [
        ('urlPatterns', 'urls'),
        ('anyHostPatterns', 'anyUrls'),
      ])
        for (final v in (vectors[urls]! as List).cast<Map<String, Object?>>())
          (
            patterns,
            DomainAllowlist.parse(
              (vectors[patterns]! as List).cast<String>(),
              allowAnyHost: true,
            ),
            v,
          ),
    ];

    for (final (patterns, list, v) in cases) {
      final url = v['url']! as String;
      final allowed = v['allowed']! as bool;
      test(
        '$patterns: $url ${allowed ? 'reaches' : 'never reaches'} the platform',
        () async {
          final Uri uri;
          try {
            uri = Uri.parse(url);
          } on FormatException {
            expect(allowed, isFalse);
            return;
          }
          await engine.start(
            TransferRequest(
              entryId: 'v',
              ordinal: 0,
              url: uri,
              partFile: _paths.partFile('v', 0),
              expectedBytes: 1,
              allowlist: list,
            ),
          );
          await settle();
          if (allowed) {
            final sent = (calls.single.arguments as Map)['url'] as String;
            // What the platform gets is the checked form: lower case, no
            // trailing dot, no port, an A-label host.
            final host = Uri.parse(sent).host;
            expect(host, normalizeHostName(host), reason: sent);
            expect(Uri.parse(sent).hasPort, isFalse, reason: sent);
            expect(events, isEmpty);
          } else {
            expect(calls, isEmpty);
            expect(
              (events.single as TransferFailed).kind,
              TransferFailureKind.unsafeLink,
            );
          }
        },
      );
    }
  });

  group('selection', () {
    test('iOS: the native engine is on only for 1 or true (task 3.45)', () {
      for (final flag in ['1', 'true']) {
        expect(useNativeTransferEngine(ios: true, flag: flag), isTrue);
      }
      for (final flag in ['', '0', 'false', 'off', 'TRUE', '2']) {
        expect(
          useNativeTransferEngine(ios: true, flag: flag),
          isFalse,
          reason: 'flag "$flag"',
        );
      }
      expect(useNativeTransferEngine(flag: '1'), isFalse);
      expect(nativeTransferFlag, isEmpty, reason: 'tests build without it');
    });

    test('the Dart engine stays selected in tests and on hosts', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(nativeTransferEngineBuilderProvider), isNull);
    });
  });

  group('Xcode project and Info.plist', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final sources = Directory('ios/Runner/Downloads')
        .listSync()
        .whereType<File>()
        .map((f) => p.basename(f.path))
        .where((n) => n.endsWith('.swift'))
        .toList();

    test('every engine source is compiled into the app target', () {
      expect(sources, hasLength(greaterThanOrEqualTo(10)));
      // The Runner target's Sources phase (the RunnerTests one is first).
      final phases = RegExp(
        r'isa = PBXSourcesBuildPhase;[^}]*?files = \(([^)]*)\)',
      ).allMatches(project).map((m) => m.group(1)!).toList();
      final runner = phases.firstWhere((f) => f.contains('AppDelegate.swift'));
      for (final name in sources) {
        expect(runner, contains('/* $name in Sources */'), reason: name);
        expect(project, contains('path = $name;'), reason: name);
      }
      expect(project, contains('path = Downloads;'));
    });

    test('no App Transport Security exception and no cleartext', () {
      expect(plist, isNot(contains('NSAppTransportSecurity')));
      expect(plist, isNot(contains('NSAllowsArbitraryLoads')));
      expect(plist, isNot(contains('NSExceptionDomains')));
    });

    test('background transfers need no extra background mode', () {
      final modes = RegExp(
        r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist)!.group(1)!;
      expect(
        RegExp('<string>([^<]*)</string>').allMatches(modes).map((m) => m[1]),
        ['audio'],
      );
    });

    test('no entitlements file was added', () {
      expect(
        Directory('ios/Runner').listSync().map((e) => p.basename(e.path)),
        isNot(contains(endsWith('.entitlements'))),
      );
      expect(project, isNot(contains('CODE_SIGN_ENTITLEMENTS')));
    });
  });

  test(
    'the Swift rules pass the shared vectors (Mac with swiftc only)',
    () async {
      final result = await Process.run('bash', [
        'ios/RunnerTests/TransferRules/run.sh',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('transfer rules: PASS'));
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: !Platform.isMacOS || !_hasSwiftc()
        ? 'needs macOS with swiftc'
        : false,
  );
}

bool _hasSwiftc() {
  try {
    return Process.runSync('which', ['swiftc']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
