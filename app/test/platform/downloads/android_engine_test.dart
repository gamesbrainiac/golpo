// The Android transfer engine's Dart side against a fake method channel and
// a fake event stream (task 3.16 of add-search-and-downloads), the restart
// reconciliation through the real `DownloadReconciler` over an in-memory
// store, the shared security vectors (the same JSON the Kotlin unit tests
// read), and the manifest entries the engine needs. What WorkManager, the
// foreground service, the notification and the native network code do on a
// device is the owner's check (device checklist in the task report).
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
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:path/path.dart' as p;

const _channel = MethodChannel(androidDownloadsChannelName);
const _root = '/data/user/0/me.nafiulis.golpo/files/Downloads';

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
  late AndroidTransferEngine engine;
  late int asks;
  late bool unmetered;

  AndroidTransferEngine build({Future<void> Function()? ask}) {
    final e = AndroidTransferEngine(
      paths: _paths,
      unmeteredOnly: (_) async => unmetered,
      titleOf: (id) async => id == 'entry-1' ? 'Dracula' : null,
      askNotificationPermission: ask ?? () async => asks++,
      platformEvents: platform.stream,
    );
    e.events.listen(events.add);
    return e;
  }

  setUp(() {
    calls.clear();
    events = [];
    asks = 0;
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

  group('start', () {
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
      engine = AndroidTransferEngine(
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

    for (final (name, url) in const [
      ('plain http', 'http://librivox.org/a.mp3'),
      ('a host off the allowlist', 'https://evil.example/a.mp3'),
      ('an IP literal', 'https://93.184.216.34/a.mp3'),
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
        expect(engine.running, isEmpty);
      });
    }

    for (final (name, path) in const [
      ('another ordinal', '$_root/entry-1/1.part'),
      (
        'a path outside',
        '/data/user/0/me.nafiulis.golpo/files/golpo_library.sqlite',
      ),
      ('a traversal', '$_root/entry-1/../../golpo_library.sqlite'),
    ]) {
      test('a part file at $name is refused without a platform call', () async {
        await engine.start(_request(partFile: path));
        await settle();
        expect(calls, isEmpty);
        expect(
          (events.single as TransferFailed).kind,
          TransferFailureKind.unknown,
        );
      });
    }

    test('a hostile entry id is refused without a platform call', () async {
      await engine.start(_request(entryId: '..', partFile: '$_root/../0.part'));
      await settle();
      expect(calls, isEmpty);
      expect(events.single, isA<TransferFailed>());
    });

    test('the platform refusing the input fails the transfer', () async {
      answer = (_) async =>
          throw PlatformException(code: 'invalid', message: 'bad header');
      await engine.start(_request());
      final failed = events.single as TransferFailed;
      expect(failed.kind, TransferFailureKind.unknown);
      expect(failed.detail, contains('refused the request: bad header'));
      expect(engine.running, isEmpty);
    });

    test('a missing platform side fails the transfer, never throws', () async {
      answer = (_) async => throw MissingPluginException();
      await engine.start(_request());
      expect(
        (events.single as TransferFailed).kind,
        TransferFailureKind.unknown,
      );
    });

    test(
      'a pause while the start is prepared keeps it off the platform',
      () async {
        final title = Completer<String?>();
        await engine.close();
        engine = AndroidTransferEngine(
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
          'lastModified': null,
        })
        ..add({'id': 'entry-1/0', 'type': 'restarted'})
        ..add({'id': 'entry-1/0', 'type': 'completed', 'bytes': 1000});
      expect(events, hasLength(3));
      final progress = events[0] as TransferProgress;
      expect(progress.id, 'entry-1/0');
      expect(progress.bytesDone, 400);
      expect(progress.etag, '"v1"');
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
      });
    }

    test('a policy refusal stays distinct from a network error', () {
      platform.add({
        'id': 'entry-1/0',
        'type': 'failed',
        'kind': 'unsafeLink',
        'detail': 'the host resolved to a private address',
      });
      expect(
        transferFailureCode((events.single as TransferFailed).kind),
        'unsafe-link',
      );
      expect(transferFailureCode(TransferFailureKind.network), 'network');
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

    test('no event follows a pause, and the platform is told', () async {
      await engine.pause('entry-1/0');
      platform.add({'id': 'entry-1/0', 'type': 'progress', 'bytesDone': 5});
      platform.add({'id': 'entry-1/0', 'type': 'completed', 'bytes': 1000});
      expect(events, isEmpty);
      expect(calls.last.method, 'pause');
      expect(calls.last.arguments, {'id': 'entry-1/0'});
    });

    test(
      'no event follows a cancel, and the platform deletes the part',
      () async {
        await engine.cancel('entry-1/0');
        platform.add({'id': 'entry-1/0', 'type': 'failed', 'kind': 'network'});
        expect(events, isEmpty);
        expect(calls.last.method, 'cancel');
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

  group('notification permission', () {
    test('asked once, at the first download', () async {
      await engine.start(_request());
      await engine.start(_request(ordinal: 1));
      await settle();
      expect(asks, 1);
    });

    test('a prompt left open never holds the download', () async {
      await engine.close();
      final never = Completer<void>();
      engine = build(ask: () => never.future);
      await engine.start(_request());
      expect(calls.single.method, 'start');
    });

    test('a refused or failing prompt changes nothing', () async {
      await engine.close();
      engine = build(ask: () async => throw StateError('denied'));
      await engine.start(_request());
      await settle();
      expect(calls.single.method, 'start');
      platform.add({'id': 'entry-1/0', 'type': 'completed', 'bytes': 1000});
      expect(events.single, isA<TransferCompleted>());
    });
  });

  group('recovery', () {
    test(
      'running and finished work is reported; the rest is dropped',
      () async {
        answer = (call) async => call.method == 'recovered'
            ? [
                {'id': 'entry-1/0', 'state': 'running'},
                {'id': 'entry-1/1', 'state': 'finished', 'bytes': 1000},
                {'id': 'entry-1/2', 'state': 'finished'},
                {'id': '../x/1', 'state': 'running'},
                {'id': 'entry-1/03', 'state': 'running'},
                {'id': 'entry-1/4', 'state': 'failed'},
                'junk',
              ]
            : null;
        final recovered = await engine.recoveredTransfers();
        expect(recovered, hasLength(2));
        expect(recovered[0], isA<RecoveredRunning>());
        expect(recovered[0].id, 'entry-1/0');
        final finished = recovered[1] as RecoveredFinished;
        expect(finished.id, 'entry-1/1');
        expect(finished.bytes, 1000);
      },
    );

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

  group('restart reconciliation', () {
    late LibraryDatabase db;
    late DriftDownloadStore store;
    late Directory dir;
    late DownloadPaths paths;
    late Set<String> acknowledged;
    late List<Map<String, Object?>> native;

    setUp(() async {
      db = LibraryDatabase(NativeDatabase.memory());
      store = DriftDownloadStore(db, clock: const SystemClock());
      dir = await Directory.systemTemp.createTemp('srd316');
      paths = DownloadPaths(p.join(dir.path, 'Downloads'));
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
      engine = AndroidTransferEngine(
        paths: paths,
        unmeteredOnly: (_) async => true,
        platformEvents: platform.stream,
      );
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<void> transferring(String id, {required int partBytes}) async {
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
      final part = File(paths.partFile(id, 0));
      await part.create(recursive: true);
      await part.writeAsBytes(List.filled(partBytes, 7));
    }

    DownloadReconciler reconciler() => DownloadReconciler(
      store: store,
      paths: paths,
      fileSystem: const IoImportFileSystem(),
      recovery: engine,
    );

    test('finished while the app was dead: adopted for verification, then '
        'acknowledged', () async {
      await transferring('a', partBytes: 1000);
      native.add({'id': 'a/0', 'state': 'finished', 'bytes': 1000});
      final report = await reconciler().reconcile();
      expect(report.adopted, ['a/0']);
      final file = (await store.files('a')).single;
      expect(file.state, DownloadFileState.downloaded);
      expect(acknowledged, {'a/0'});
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

    test(
      'failed or gone while the app was dead: resumed from the part file',
      () async {
        await transferring('c', partBytes: 250);
        final report = await reconciler().reconcile();
        expect(report.adopted, isEmpty);
        expect(report.resumed, ['c/0']);
        expect((await store.files('c')).single.bytesDone, 250);
      },
    );

    test('a finished report whose part file is short is not adopted', () async {
      await transferring('d', partBytes: 10);
      native.add({'id': 'd/0', 'state': 'finished', 'bytes': 1000});
      final report = await reconciler().reconcile();
      expect(report.adopted, isEmpty);
      expect((await store.files('d')).single.state, DownloadFileState.pending);
    });
  });

  group('shared security vectors', () {
    final vectors = jsonDecode(
      File('test/platform/downloads/fixtures/transfer_security_vectors.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;

    test('the patterns are in the normal form the platform requires', () {
      for (final key in const [
        'hostPatterns',
        'urlPatterns',
        'anyHostPatterns',
      ]) {
        final patterns = (vectors[key]! as List).cast<String>();
        expect(
          DomainAllowlist.parse(patterns, allowAnyHost: true).patterns,
          patterns,
        );
      }
    });

    for (final (patterns, hosts) in const [
      ('hostPatterns', 'hosts'),
      ('anyHostPatterns', 'anyHosts'),
    ]) {
      test('host matching of $hosts', () {
        final list = DomainAllowlist.parse(
          (vectors[patterns]! as List).cast<String>(),
          allowAnyHost: true,
        );
        for (final v
            in (vectors[hosts]! as List).cast<Map<String, Object?>>()) {
          final host = v['host']! as String;
          expect(normalizeHostName(host), v['normalized'], reason: host);
          expect(list.allowsHost(host), v['allowed'], reason: host);
        }
      });
    }

    for (final (patterns, urls) in const [
      ('urlPatterns', 'urls'),
      ('anyHostPatterns', 'anyUrls'),
    ]) {
      test('URL checks of $urls', () {
        final list = DomainAllowlist.parse(
          (vectors[patterns]! as List).cast<String>(),
          allowAnyHost: true,
        );
        for (final v in (vectors[urls]! as List).cast<Map<String, Object?>>()) {
          final url = v['url']! as String;
          bool allowed;
          try {
            final uri = Uri.parse(url);
            allowed =
                SecureTransferPolicy.urlRefusal(
                  TransferRequest(
                    entryId: 'e',
                    ordinal: 0,
                    url: uri,
                    partFile: '/x',
                    expectedBytes: 1,
                    allowlist: list,
                  ),
                  uri,
                ) ==
                null;
          } on FormatException {
            allowed = false;
          }
          expect(allowed, v['allowed'], reason: url);
          // A native answer may only be stricter.
          if (v['native'] case final bool native) {
            expect(native && !allowed, isFalse, reason: url);
          }
        }
      });
    }

    test('address ranges', () {
      for (final v
          in (vectors['addresses']! as List).cast<Map<String, Object?>>()) {
        final text = v['address']! as String;
        expect(classifyAddressText(text).name, v['category'], reason: text);
      }
    });
  });

  group('selection rule (task 3.45), the platform passed in, not the host', () {
    for (final flag in ['', '1', 'true']) {
      test('Android: flag "$flag" turns the native engine on', () {
        expect(useNativeTransferEngine(android: true, flag: flag), isTrue);
      });
    }
    for (final flag in ['0', 'false']) {
      test('Android: flag "$flag" builds without the native engine', () {
        expect(useNativeTransferEngine(android: true, flag: flag), isFalse);
      });
    }
    for (final flag in ['off', 'no', 'TRUE', 'False', ' 0', '2']) {
      test('Android: an unknown flag "$flag" counts as not given (on)', () {
        expect(useNativeTransferEngine(android: true, flag: flag), isTrue);
      });
    }
    for (final flag in ['', '0', 'false', '1', 'true', 'off']) {
      test('neither Android nor iOS: flag "$flag" never uses it', () {
        expect(useNativeTransferEngine(flag: flag), isFalse);
      });
    }
    test('the flag is empty in tests, which build without it', () {
      expect(nativeTransferFlag, isEmpty);
    });
  });

  test('the Dart engine stays selected off Android (hosts, tests, iOS)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(nativeTransferEngineBuilderProvider), isNull);
  });

  group('manifest', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();

    test('declares the data sync foreground service permission', () {
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>',
        ),
      );
    });

    test("WorkManager's foreground service is dataSync and not exported", () {
      final service = RegExp(
        r'<service\s+android:name="androidx\.work\.impl\.foreground\.SystemForegroundService"[^>]*>',
      ).firstMatch(manifest)?.group(0);
      expect(service, isNotNull);
      expect(service, contains('android:foregroundServiceType="dataSync"'));
      expect(service, contains('android:exported="false"'));
    });

    test('nothing of the engine is exported or has an intent filter', () {
      expect(manifest, isNot(contains('TransferWorker')));
      expect(manifest, isNot(contains('DownloadsChannel')));
    });

    test('no cleartext and no extra trust', () {
      expect(manifest, isNot(contains('usesCleartextTraffic="true"')));
      expect(manifest, isNot(contains('networkSecurityConfig')));
    });

    test('WorkManager is pinned to an exact version', () {
      expect(
        RegExp(
          r'implementation\("androidx\.work:work-runtime-ktx:\d+\.\d+\.\d+"\)',
        ).hasMatch(gradle),
        isTrue,
      );
    });
  });
}
