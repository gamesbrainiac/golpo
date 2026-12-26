// Android downloads that go on without the app (task 3.46 of
// add-search-and-downloads, design D13): the real DownloadManager,
// reconciler and AndroidTransferEngine over real files and a fake platform
// that follows the rules of `DownloadsChannel.kt` and `EntryQueue.kt` (one
// queue per entry, in order; a stop takes the whole entry; a failure drops
// what is behind it; what finished is remembered). The Kotlin side is
// tested in `EntryQueueTest.kt`; the two together only on a device.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:path/path.dart' as p;

const _channel = MethodChannel(androidDownloadsChannelName);
const _size = 100;

/// The Android side. Survives the app: [events] is null while it is dead.
final class _Platform {
  final requests = <String, Map<int, Map<Object?, Object?>>>{};
  final accepting = <String>{};
  final finished = <String, int>{};
  final calls = <MethodCall>[];
  StreamController<Object?>? events;

  /// Files whose bytes came over the network, in order.
  final fetched = <String>[];

  /// Ordinals whose link answers 403.
  final refused = <int>{};

  /// Answers every `handOver` with this when set.
  bool? handOverAnswer;

  Iterable<MethodCall> named(String method) =>
      calls.where((c) => c.method == method);

  List<String> get held => [
    for (final e in requests.entries)
      for (final o in e.value.keys.toList()..sort()) '${e.key}/$o',
  ];

  Future<Object?> answer(MethodCall call) async {
    calls.add(call);
    final args = call.arguments as Map<Object?, Object?>?;
    switch (call.method) {
      case 'start':
        final entry = args!['entryId']! as String;
        accepting.add(entry);
        (requests[entry] ??= {})[args['ordinal']! as int] = args;
      case 'handOver':
        final entry = args!['entryId']! as String;
        if (!(handOverAnswer ?? accepting.contains(entry))) return false;
        for (final r in args['requests']! as List) {
          (requests[entry] ??= {})[(r as Map)['ordinal'] as int] = r;
        }
        return true;
      case 'pause' || 'cancel':
        _stop((args!['id']! as String).split('/').first);
      case 'recovered':
        requests.keys.toList().forEach(_stop);
        return [
          for (final e in finished.entries)
            {'id': e.key, 'state': 'finished', 'bytes': e.value},
        ];
      case 'acknowledge':
        final id = args!['id']! as String;
        if (finished.remove(id) == null) _stop(id.split('/').first);
    }
    return null;
  }

  void _stop(String entry) {
    requests.remove(entry);
    accepting.remove(entry);
  }

  /// Runs the first stored file of [entry] to its end; false when none is.
  bool runNext(String entry) {
    final files = requests[entry];
    if (files == null || files.isEmpty) return false;
    final ordinal = (files.keys.toList()..sort()).first;
    final request = files[ordinal]!;
    final id = '$entry/$ordinal';
    if (refused.contains(ordinal)) {
      _stop(entry);
      events?.add({
        'id': id,
        'type': 'failed',
        'kind': 'linkRejected',
        'detail': 'HTTP 403',
      });
      return true;
    }
    final part = File(request['partFile']! as String);
    if (!part.existsSync() || part.lengthSync() != _size) {
      fetched.add(id);
      part
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(_size, ordinal));
    }
    finished[id] = _size;
    files.remove(ordinal);
    if (files.isEmpty) requests.remove(entry);
    events
      ?..add({'id': id, 'type': 'progress', 'bytesDone': _size})
      ..add({'id': id, 'type': 'completed', 'bytes': _size});
    return true;
  }
}

final class _Handoff implements HandoffHandler {
  final done = <HandoffRequest>[];
  final bytes = <int>[];

  @override
  Future<void> handOff(HandoffRequest request) async {
    done.add(request);
    for (final f in request.files) {
      bytes.add(File(f.path).readAsBytesSync().first);
    }
  }
}

final class _Links implements DescriptorSource {
  int calls = 0;
  late DownloadDescriptor Function() next;

  @override
  Future<DescriptorFetch> fetch(DownloadEntry entry, CancelToken cancel) async {
    calls++;
    return DescriptorFetched(next());
  }
}

DownloadDescriptor _descriptor(int files, {String slug = 'old'}) =>
    DownloadDescriptor(
      files: [
        for (var i = 0; i < files; i++)
          DownloadFile(
            url: Uri.parse('https://archive.org/$slug/$i.mp3'),
            sizeBytes: _size,
            mimeType: 'audio/mpeg',
          ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Platform platform;
  late LibraryDatabase db;
  late DriftDownloadStore store;
  late Directory dir;
  late DownloadPaths paths;
  late _Handoff handoff;
  late _Links links;
  late AndroidTransferEngine engine;
  late DownloadManager manager;
  late bool unmetered;
  late StreamController<void> rules;
  late int descriptorFiles;
  var ids = 0;

  void open() {
    platform.events = StreamController<Object?>.broadcast(sync: true);
    rules = StreamController<void>.broadcast(sync: true);
    engine = AndroidTransferEngine(
      paths: paths,
      unmeteredOnly: (_) async => unmetered,
      titleOf: (_) async => 'Beacon',
      platformEvents: platform.events!.stream,
      networkRuleChanges: rules.stream,
    );
    manager = DownloadManager(
      store: store,
      engine: engine,
      clock: const SystemClock(),
      paths: paths,
      finisher: VerifyingFileFinisher(paths: paths),
      handoff: HandoffRegistry()..register(DownloadKind.audiobook, handoff),
      allowlistFor: (_) => DomainAllowlist.parse(const ['archive.org']),
      descriptorLookup: (_) async => _descriptor(descriptorFiles, slug: 'new'),
      descriptorRefresher: DescriptorRefresher(
        links,
        clock: const SystemClock(),
      ),
      confirmCancel: (_) async => true,
      idGenerator: () => 'id-${++ids}',
    );
  }

  /// Lets the platform calls, the lane and the verifications finish.
  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 20; j++) {
        await Future<void>.delayed(Duration.zero);
      }
      await manager.idle;
    }
  }

  setUp(() async {
    platform = _Platform();
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftDownloadStore(db, clock: const SystemClock());
    dir = await Directory.systemTemp.createTemp('srd346');
    paths = DownloadPaths(p.join(dir.path, 'Downloads'));
    handoff = _Handoff();
    links = _Links()..next = () => _descriptor(descriptorFiles, slug: 'new');
    unmetered = true;
    ids = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (c) => platform.answer(c));
    open();
  });

  /// The process is gone; the platform goes on.
  Future<void> die() async {
    final events = platform.events;
    platform.events = null;
    await manager.dispose();
    await engine.close();
    await rules.close();
    await events?.close();
  }

  Future<DownloadLaunchReport> reopen() async {
    open();
    final report = await manager.launch(
      DownloadReconciler(
        store: store,
        paths: paths,
        fileSystem: const IoImportFileSystem(),
        recovery: engine,
      ),
    );
    await settle();
    return report;
  }

  tearDown(() async {
    await die();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    await db.close();
    await dir.delete(recursive: true);
  });

  /// Enqueues a title of [files] files; its entry id.
  Future<String> download(int files, {String item = 'beacon'}) async {
    descriptorFiles = files;
    final outcome = await manager.enqueue(
      DownloadRequest(
        pluginId: 'librivox',
        itemId: item,
        title: 'Beacon',
        descriptor: _descriptor(files),
      ),
    );
    await settle();
    return (outcome as EnqueueAccepted).record.entry.id;
  }

  Future<List<DownloadFileState>> states(String id) async => [
    for (final f in await store.files(id)) f.state,
  ];

  List<String> all(String id, int files) => [
    for (var i = 0; i < files; i++) '$id/$i',
  ];

  group('handing over', () {
    test('one start, then the rest in batches with their place', () async {
      final id = await download(45);
      expect(platform.named('start'), hasLength(1));
      final batches = [
        for (final c in platform.named('handOver'))
          ((c.arguments as Map)['requests'] as List).length,
      ];
      expect(batches, [20, 20, 4]);
      expect(platform.held, all(id, 45));
      final last = platform.requests[id]![44]!;
      expect(last['entryBytes'], 45 * _size);
      expect(last['bytesBefore'], 44 * _size);
      expect(last['allowlist'], ['archive.org']);
      expect(last['unmeteredOnly'], isTrue);
    });

    test('with the app there: every file is taken over where it is, none is '
        'asked for twice, the book is handed off once', () async {
      final id = await download(5);
      while (platform.runNext(id)) {
        await settle();
      }
      expect(platform.named('start'), hasLength(1));
      expect(platform.fetched, all(id, 5));
      expect(handoff.done, hasLength(1));
      expect(handoff.bytes, [0, 1, 2, 3, 4]);
    });

    test('the platform ahead of the app by several files changes '
        'nothing', () async {
      final id = await download(5);
      while (platform.runNext(id)) {}
      await settle();
      expect(platform.named('start'), hasLength(1));
      expect(platform.fetched, all(id, 5));
      expect(handoff.done, hasLength(1));
    });

    test('a platform that takes nothing: file by file, as before', () async {
      platform.handOverAnswer = false;
      final id = await download(3);
      while (platform.runNext(id)) {
        await settle();
      }
      expect([
        for (final c in platform.named('start')) (c.arguments as Map)['id'],
      ], all(id, 3));
      expect(handoff.done, hasLength(1));
    });

    test('a file that fails its check is fetched again, before the next is '
        'finished with, and only it', () async {
      final id = await download(3);
      platform.runNext(id);
      // Cut short on the disk after the platform was done with it.
      File(paths.partFile(id, 0)).writeAsBytesSync([1]);
      await settle();
      while (platform.runNext(id)) {
        await settle();
      }
      expect(platform.fetched, ['$id/0', '$id/0', '$id/1', '$id/2']);
      expect(handoff.done, hasLength(1));
    });
  });

  group('the app gone after the first file', () {
    for (final done in [0, 2, 5]) {
      test('$done more finished meanwhile: each recorded once, none fetched '
          'twice', () async {
        final id = await download(6);
        platform.runNext(id);
        await settle();
        await die();
        for (var i = 0; i < done; i++) {
          expect(platform.runNext(id), isTrue, reason: 'goes on by itself');
        }
        final report = await reopen();
        expect(report.reconciled.adopted, all(id, 6).skip(1).take(done));
        expect(platform.finished.keys, isEmpty, reason: 'acknowledged');
        while (platform.runNext(id)) {
          await settle();
        }
        expect(platform.fetched, all(id, 6));
        expect(handoff.done, hasLength(1));
        expect(handoff.bytes, [0, 1, 2, 3, 4, 5]);
        expect(
          (await store.find(id))!.entry.state,
          DownloadEntryState.finished,
        );
      });
    }

    test('an expired link then: the platform stops there; the next start '
        'asks for new links and goes on with that file', () async {
      final id = await download(4);
      await die();
      platform
        ..runNext(id)
        ..refused.add(1)
        ..runNext(id);
      expect(platform.runNext(id), isFalse, reason: 'no file is skipped');
      expect(platform.held, isEmpty, reason: 'no old link is kept');
      platform.refused.clear();
      await reopen();
      expect(platform.requests[id]![1]!['url'], contains('/new/1.mp3'));
      expect((await store.files(id))[1].attempts, 1);
      while (platform.runNext(id)) {
        await settle();
      }
      expect(platform.fetched, all(id, 4));
      expect(handoff.done, hasLength(1));
    });
  });

  test('an expired link ahead with the app there: one refresh, then new links '
      'for all that is left', () async {
    final id = await download(4);
    platform
      ..refused.add(1)
      ..runNext(id)
      // Refused before the app has even checked file 0.
      ..runNext(id)
      ..refused.clear();
    await settle();
    expect(links.calls, 1);
    expect(platform.held, all(id, 4).skip(1));
    for (final r in platform.requests[id]!.values) {
      expect(r['url'], contains('/new/'));
    }
    expect((await store.files(id))[1].attempts, 1);
    while (platform.runNext(id)) {
      await settle();
    }
    expect(platform.fetched, all(id, 4));
    expect(links.calls, 1);
  });

  group('stopping', () {
    test('a pause takes back every file; a resume goes on', () async {
      final id = await download(4);
      platform.runNext(id);
      await settle();
      expect(platform.held, hasLength(3), reason: 'control');
      await manager.pause(id);
      expect(platform.held, isEmpty);
      platform.events!.add({'id': '$id/2', 'type': 'completed', 'bytes': 9});
      await settle();
      expect((await states(id))[2], DownloadFileState.pending);
      await manager.resume(id);
      await settle();
      expect(platform.held, all(id, 4).skip(1));
    });

    test('a cancel takes back every file', () async {
      final id = await download(4);
      await manager.cancel(id);
      await settle();
      expect(platform.held, isEmpty);
      expect(Directory(paths.entryDirectory(id)).existsSync(), isFalse);
    });

    test('removing the plugin takes back both of its titles', () async {
      await download(4);
      await download(4, item: 'second');
      expect(platform.held, hasLength(8), reason: 'control');
      await manager.cancelAllFor('librivox');
      await settle();
      expect(platform.held, isEmpty);
    });

    test('a pause while files are still being sent: no more follow', () async {
      final id = await download(1);
      await manager.cancel(id);
      final gate = Completer<bool>();
      var sent = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (c) async {
            if (c.method == 'handOver') {
              sent++;
              await gate.future;
            }
            return platform.answer(c);
          });
      final second = await download(45, item: 'second');
      expect(sent, 1);
      await engine.pause('$second/0');
      gate.complete(true);
      await settle();
      expect(sent, 1);
      expect(platform.held, isEmpty);
    });
  });

  test('"Wi-Fi only" changed: the files handed over follow it', () async {
    final id = await download(4);
    unmetered = false;
    rules.add(null);
    await settle();
    expect(platform.named('networkRule').single.arguments, {
      'entryId': id,
      'unmeteredOnly': false,
    });
  });
}
