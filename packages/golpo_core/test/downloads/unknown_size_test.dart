@TestOn('vm')
@Timeout(Duration(seconds: 60))
library;

// add-companion-texts task 1.17: a file of unknown size is allowed ONLY for
// the one file of a `text` entry, granted explicitly by the manager
// (`TransferRequest.maxBytesWhenUnknown`). Everything else keeps main's
// behaviour: a zero size is a limit violation, and the engine aborts at the
// first byte. The transfer of an unknown-size text is bounded (the cap,
// `Content-Length` over the cap, a length that disagrees with the bytes) and
// never treats a cut connection as a complete file.

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_range_server.dart';
import '../support/import_test_file_systems.dart';
import '../support/range_engine_rig.dart';

const _cap = 4000;

DownloadDescriptor _unsized({int files = 1}) => DownloadDescriptor(
  files: [
    for (var i = 0; i < files; i++)
      DownloadFile(
        url: Uri.https(rigFileHost, '/t/$i.epub'),
        sizeBytes: DownloadLimits.unknownFileSize,
        mimeType: 'application/epub+zip',
      ),
  ],
);

void main() {
  group('the limits', () {
    test('only the one file of a text may have no size', () {
      expect(checkDownloadSizes([0]), DownloadLimitViolation.fileSizeMissing);
      expect(
        checkDownloadSizes([100, 0]),
        DownloadLimitViolation.fileSizeMissing,
      );
      expect(
        checkDownloadSizes([-1], allowUnknownSize: true),
        DownloadLimitViolation.fileSizeMissing,
      );
      expect(
        checkDownloadSizes([0, 0], allowUnknownSize: true),
        DownloadLimitViolation.fileSizeMissing,
      );
      expect(checkDownloadSizes([0], allowUnknownSize: true), isNull);
      expect(checkDownloadSizes([1]), isNull);
    });

    test('a descriptor check depends on the kind', () {
      expect(
        checkDownloadDescriptor(_unsized()),
        DownloadLimitViolation.fileSizeMissing,
      );
      expect(
        checkDownloadDescriptor(_unsized(), kind: DownloadKind.text),
        isNull,
      );
      expect(
        checkDownloadDescriptor(_unsized(files: 2), kind: DownloadKind.text),
        DownloadLimitViolation.fileSizeMissing,
      );
    });
  });

  group('the manager', () {
    late DownloadManagerRig rig;
    tearDown(() => rig.close());

    test('refuses an audiobook file with no size and stores nothing', () async {
      rig = DownloadManagerRig();
      final outcome = await rig.enqueue('Evil', descriptor: _unsized());
      expect(outcome, isA<EnqueueRejected>());
      expect(
        (outcome as EnqueueRejected).violation,
        DownloadLimitViolation.fileSizeMissing,
      );
      expect(await rig.store.queue(), isEmpty);
      expect(rig.engine.started, isEmpty);
    });

    test('refuses a text of two files, sized or not', () async {
      rig = DownloadManagerRig();
      final outcome = await rig.enqueue(
        'Two',
        kind: DownloadKind.text,
        descriptor: _unsized(files: 2),
      );
      expect(
        (outcome as EnqueueRejected).violation,
        DownloadLimitViolation.textNeedsOneFile,
      );
    });

    test(
      'grants the cap to the one file of a text, and to nothing else',
      () async {
        rig = DownloadManagerRig();
        await rig.enqueue(
          'Text',
          kind: DownloadKind.text,
          descriptor: _unsized(),
        );
        await rig.enqueue('Book');
        final text = rig.engine.started.firstWhere(
          (r) => r.entryId == rig.idOf('Text'),
        );
        final book = rig.engine.started.firstWhere(
          (r) => r.entryId == rig.idOf('Book'),
        );
        expect(text.expectedBytes, 0);
        expect(text.maxBytesWhenUnknown, DownloadLimits.maxUnknownSizeBytes);
        expect(book.maxBytesWhenUnknown, isNull);
      },
    );

    test('a sized text gets no permission', () async {
      rig = DownloadManagerRig();
      await rig.enqueue(
        'Sized',
        kind: DownloadKind.text,
        descriptor: DownloadManagerRig.descriptor(slug: 's', sizeBytes: 500),
      );
      expect(rig.engine.started.single.maxBytesWhenUnknown, isNull);
    });

    test('the free-space check counts an unknown size at the cap', () async {
      rig = DownloadManagerRig(freeBytes: 50 * 1024 * 1024);
      await rig.enqueue(
        'Text',
        kind: DownloadKind.text,
        descriptor: _unsized(),
      );
      expect(rig.engine.started, isEmpty);
      final entry = await rig.entryOf('Text');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, 'low-storage');
      final shortfall = await rig.manager.storageShortfall(entry.id);
      expect(
        shortfall!.neededBytes,
        StoragePolicy.requiredFor(DownloadLimits.maxUnknownSizeBytes),
      );
      expect(shortfall.freeBytes, 50 * 1024 * 1024);
    });

    test('enough free space for the cap starts it', () async {
      rig = DownloadManagerRig(freeBytes: 200 * 1024 * 1024);
      await rig.enqueue(
        'Text',
        kind: DownloadKind.text,
        descriptor: _unsized(),
      );
      expect(rig.transferringTitles, ['Text']);
    });

    test(
      'a refresh that drops the size of a sized entry is a change',
      () async {
        rig = DownloadManagerRig();
        await rig.enqueue(
          'Text',
          kind: DownloadKind.text,
          descriptor: DownloadManagerRig.descriptor(slug: 's', sizeBytes: 500),
        );
        final record = (await rig.store.find(rig.idOf('Text')))!;
        final current = rig.manager.descriptorOf(rig.idOf('Text'))!;
        expect(
          compareRefreshedDescriptor(record, current, _unsized()),
          RefreshMismatch.size,
        );
      },
    );
  });

  group('the reconciler', () {
    late DownloadManagerRig rig;
    late MemoryImportFileSystem mem;
    late DownloadReconciler reconciler;
    final paths = DownloadPaths('/downloads');

    setUp(() {
      mem = MemoryImportFileSystem();
      rig = DownloadManagerRig(fileSystem: mem);
      reconciler = DownloadReconciler(
        store: rig.store,
        paths: paths,
        fileSystem: mem,
      );
    });
    tearDown(() => rig.close());

    String part(String title) => paths.partFile(rig.idOf(title), 0);

    test(
      'keeps the part file of an unknown-size text and resumes from it',
      () async {
        await rig.enqueue(
          'Text',
          kind: DownloadKind.text,
          descriptor: _unsized(),
        );
        await rig.store.update(
          rig.idOf('Text'),
          files: const [DownloadFilePatch(0, bytesDone: 2000)],
        );
        mem.addGeneratedFile(part('Text'), 3000);
        final report = await reconciler.reconcile();
        expect(report.restarted, isEmpty);
        expect(mem.lengthOf(part('Text')), 3000);
        final file = (await rig.store.files(rig.idOf('Text'))).single;
        expect(file.bytesDone, 3000);
        expect(file.sizeBytes, 0);
      },
    );

    test('a transfer the engine finished while the app was away learns its '
        'size', () async {
      await rig.enqueue(
        'Text',
        kind: DownloadKind.text,
        descriptor: _unsized(),
      );
      await rig.store.update(
        rig.idOf('Text'),
        files: const [
          DownloadFilePatch(0, state: DownloadFileState.transferring),
        ],
      );
      mem.addGeneratedFile(part('Text'), 3000);
      final native = DownloadReconciler(
        store: rig.store,
        paths: paths,
        fileSystem: mem,
        recovery: _Finished(
          RecoveredFinished(rig.idOf('Text'), 0, bytes: 3000),
        ),
      );
      final report = await native.reconcile();
      expect(report.adopted, ['${rig.idOf('Text')}/0']);
      final file = (await rig.store.files(rig.idOf('Text'))).single;
      expect(file.sizeBytes, 3000);
      expect(file.bytesDone, 3000);
    });
  });

  group('the transfer', () {
    late FakeRangeServer server;
    late RangeEngineRig rig;

    setUpAll(() async => server = await FakeRangeServer.start());
    setUp(() async {
      await server.reset();
      rig = await RangeEngineRig.start(server: server);
    });
    tearDown(() => rig.close());

    TransferRequest request(
      String name, {
      int size = 3000,
      int? cap = _cap,
      Map<String, Object> params = const {},
    }) => rig.request(
      name,
      size: size,
      expected: 0,
      params: params,
      maxWhenUnknown: cap,
    );

    Future<void> expectServed(String name, int size) async {
      expect(File(rig.partFile(name)).lengthSync(), size);
      expect(
        await RangeEngineRig.sha256OfFile(rig.partFile(name)),
        await server.sha256Of(size),
      );
    }

    test('without the permission a zero size is main\'s: aborted at the first '
        'byte', () async {
      final last = await rig.run(request('none.bin', cap: null));
      expect(last, isA<TransferFailed>());
      expect((last as TransferFailed).kind, TransferFailureKind.tooMuchData);
      expect(File(rig.partFile('none.bin')).existsSync(), isFalse);
    });

    test('runs to the end of the response', () async {
      final last = await rig.run(request('whole.bin'));
      expect(last, isA<TransferCompleted>());
      expect((last as TransferCompleted).bytes, 3000);
      await expectServed('whole.bin', 3000);
    });

    test(
      'a Content-Length over the cap is refused before a byte is written',
      () async {
        final last = await rig.run(request('big.bin', size: 9000));
        expect((last as TransferFailed).kind, TransferFailureKind.tooMuchData);
        expect(File(rig.partFile('big.bin')).existsSync(), isFalse);
        expect(await server.requests(), hasLength(1));
      },
    );

    test('a chunked body over the cap is stopped at the cap', () async {
      final last = await rig.run(
        request('big2.bin', size: 9000, params: {'chunked': 1}),
      );
      expect((last as TransferFailed).kind, TransferFailureKind.tooMuchData);
      expect(
        rig.files.maxLength[rig.partFile('big2.bin')] ?? 0,
        lessThanOrEqualTo(_cap),
      );
    });

    test(
      'a body shorter than its Content-Length is never a clean end',
      () async {
        // Always short: the retries run out and the transfer fails.
        final last = await rig.run(
          request('short.bin', params: {'wrongLength': 500}),
        );
        expect(last, isA<TransferFailed>());
        expect(File(rig.partFile('short.bin')).existsSync(), isTrue);
      },
    );

    test(
      'a short body once is retried from the part file and completes',
      () async {
        final last = await rig.run(
          request('short1.bin', params: {'wrongLength': 500, 'times': 1}),
        );
        expect(last, isA<TransferCompleted>());
        await expectServed('short1.bin', 3000);
        final log = await server.requests();
        // Short, then a resume the server cannot satisfy (416), then a restart.
        expect(log.first['range'], isNull);
        expect(log.last['range'], isNull);
        expect(log.length, greaterThan(1));
      },
    );

    test('a chunked body cut half way is retried and completes (with a '
        'validator: resumed)', () async {
      final last = await rig.run(
        request(
          'cut.bin',
          params: {'chunked': 1, 'dropAfter': 1200, 'times': 1},
        ),
      );
      expect(last, isA<TransferCompleted>());
      await expectServed('cut.bin', 3000);
      final log = await server.requests();
      expect(log, hasLength(2));
      expect(log.last['range'], 'bytes=1200-');
      expect(log.last['ifRange'], isNotNull);
    });

    test('a chunked body cut half way without a validator restarts from '
        'zero and completes', () async {
      final req = request(
        'cut2.bin',
        params: {
          'chunked': 1,
          'dropAfter': 1200,
          'times': 1,
          'validators': 'none',
        },
      );
      final last = await rig.run(req);
      expect(last, isA<TransferCompleted>());
      await expectServed('cut2.bin', 3000);
      final log = await server.requests();
      expect(log, hasLength(2));
      expect(log.last['range'], isNull);
      expect(rig.eventsOf(req.id).whereType<TransferRestarted>(), hasLength(1));
    });

    test(
      'a chunked body that is always cut fails, it never completes',
      () async {
        final last = await rig.run(
          request(
            'cut3.bin',
            params: {'chunked': 1, 'dropAfter': 1200, 'validators': 'none'},
          ),
        );
        expect(last, isA<TransferFailed>());
      },
    );
  });
}

final class _Finished implements TransferRecoverySource {
  _Finished(this._report);

  final RecoveredTransfer _report;

  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async => [_report];

  @override
  Future<void> acknowledge(String id) async {}
}
