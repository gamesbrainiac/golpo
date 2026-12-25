import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/import_test_file_systems.dart';
import '../support/zip_fixtures.dart';

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

final Uint8List _mp3 = File('$_audioDir/tagged.mp3').readAsBytesSync();

/// Counts the engine's copies, to prove staged files are moved instead.
final class _CountingEngine implements CopyEngine {
  _CountingEngine(this._inner);
  final CopyEngine _inner;
  int copies = 0;

  @override
  Future<CopyResult> copy(
    CopyJob job, {
    required ImportCancelToken cancelToken,
    void Function(int bytesCopied)? onProgress,
  }) {
    copies++;
    return _inner.copy(job, cancelToken: cancelToken, onProgress: onProgress);
  }
}

/// Records the largest slice fed to and produced by the inflater.
final class _MeasuringInflater implements ZipInflater {
  _MeasuringInflater(this._env);
  final _Env _env;
  final ZipInflater _inner = createIoZipInflater();

  @override
  Uint8List add(Uint8List chunk) {
    if (chunk.length > _env.largestSlice) _env.largestSlice = chunk.length;
    return _measure(_inner.add(chunk));
  }

  @override
  Uint8List finish() => _measure(_inner.finish());

  Uint8List _measure(Uint8List out) {
    if (out.length > _env.largestOutput) _env.largestOutput = out.length;
    return out;
  }
}

final class _Env {
  _Env({this.limits = const ZipImportLimits(), this.free}) {
    tmp = Directory.systemTemp.createTempSync('golpo_zip_');
    final real = tmp.resolveSymbolicLinksSync();
    root = Directory('$real/root')..createSync();
    input = Directory('$real/in')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    engine = _CountingEngine(InProcessCopyEngine(hooked));
    importer = ZipImporter(
      pipelineFor: (copyEngine) => ImportPipeline(
        repository: repo,
        metadataReader: const TagMetadataReader(),
        storageRoot: FixedStorageRoot(root.path),
        fileSystem: hooked,
        copyEngine: copyEngine,
        progressInterval: Duration.zero,
      ),
      copyEngine: engine,
      repository: repo,
      fileSystem: hooked,
      lister: fs,
      storageRoot: FixedStorageRoot(root.path),
      inflater: () => _MeasuringInflater(this),
      freeSpaceBytes: () async => free,
      limits: limits,
    );
  }

  final ZipImportLimits limits;
  int? free;
  late final Directory tmp;
  late final Directory root;
  late final Directory input;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final _CountingEngine engine;
  late final ZipImporter importer;
  final IoImportFileSystem fs = const IoImportFileSystem();
  late final HookedFileSystem hooked = HookedFileSystem(fs);
  int largestSlice = 0;
  int largestOutput = 0;

  String zip(String name, List<ZipFixtureEntry> entries) {
    final file = File('${input.path}/$name')
      ..writeAsBytesSync(buildZip(entries));
    return file.path;
  }

  String raw(String name, List<int> bytes) {
    final file = File('${input.path}/$name')..writeAsBytesSync(bytes);
    return file.path;
  }

  Future<ZipImportResult> import(
    String path, {
    ImportCancelToken? token,
    void Function(int done, int total)? onExtract,
  }) => importer.importZipFile(
    path,
    cancelToken: token,
    onExtractProgress: onExtract,
  );

  /// Files (not directories) under the storage root, relative paths.
  List<String> rootFiles() => [
    for (final e in root.listSync(recursive: true))
      if (e is File) e.path.substring(root.path.length + 1),
  ]..sort();

  /// Everything under the input directory except the archives.
  List<String> strayInputs() => [
    for (final e in input.listSync(recursive: true))
      if (!e.path.endsWith('.zip')) e.path,
  ];

  bool get stagingExists =>
      Directory('${root.path}/${ZipImportLayout.stagingDirectory}')
          .existsSync();

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

List<ZipFixtureEntry> _mp3s(int count, {String prefix = ''}) => [
  for (var i = 1; i <= count; i++)
    ZipFixtureEntry('$prefix${i.toString().padLeft(2, '0')}.mp3', _mp3),
];

void main() {
  late _Env env;
  tearDown(() => env.dispose());

  group('a zip of audio', () {
    setUp(() => env = _Env());

    test(
      'ten mp3 files become one book with ten parts, moved not copied',
      () async {
        final result = await env.import(env.zip('Book.zip', _mp3s(10)));

        expect(result.summary.imported, hasLength(1));
        expect(result.skippedEntries, isEmpty);
        final details = (await env.repo.getBook(
          result.summary.imported.single.bookId,
        ))!;
        expect(
          [for (final f in details.files) f.relativePath],
          [for (var i = 1; i <= 10; i++) '${i.toString().padLeft(2, '0')}.mp3'],
        );
        expect(env.engine.copies, 0, reason: 'staged files are renamed');
        expect(env.stagingExists, isFalse);
        expect(
          env.rootFiles().where((f) => !f.startsWith('Books/')),
          everyElement(startsWith('Covers/')),
        );
        expect(
          env.rootFiles().where((f) => f.startsWith('Books/')),
          hasLength(10),
        );
      },
    );

    test('one top folder is the book, not a folder of one book', () async {
      final result = await env.import(
        env.zip('x.zip', [
          ZipFixtureEntry.folder('My Book/'),
          ..._mp3s(2, prefix: 'My Book/'),
        ]),
      );
      expect(result.summary.imported, hasLength(1));
      expect(result.folder!.createdFolderIds, isEmpty);
    });

    test('several top folders become a library folder of books', () async {
      final result = await env.import(
        env.zip('Series.zip', [
          ..._mp3s(2, prefix: 'Book One/'),
          ..._mp3s(3, prefix: 'Book Two/'),
        ]),
      );
      expect(result.summary.imported, hasLength(2));
      expect(result.folder!.createdFolderIds, hasLength(1));
      final folder = (await env.repo.getItem(
        result.folder!.createdFolderIds.single,
      ))!;
      expect(folder.title, 'Series');
    });

    test('other files are ignored, not extracted', () async {
      final result = await env.import(
        env.zip('Book.zip', [
          ..._mp3s(1),
          ZipFixtureEntry('readme.txt', 'hello'.codeUnits),
          ZipFixtureEntry('__MACOSX/._01.mp3', [0, 5, 22, 7]),
          ZipFixtureEntry('.hidden.mp3', _mp3),
        ]),
      );
      expect(result.summary.imported, hasLength(1));
      expect(result.ignoredEntries, [
        'readme.txt',
        '__MACOSX/._01.mp3',
        '.hidden.mp3',
      ]);
      expect(result.skippedEntries, isEmpty);
    });

    test('a stored (uncompressed) archive works too', () async {
      final result = await env.import(
        env.zip('Book.zip', [
          for (var i = 1; i <= 3; i++)
            ZipFixtureEntry('$i.mp3', _mp3, method: 0),
        ]),
      );
      expect(result.summary.imported, hasLength(1));
    });
  });

  group('unsafe entries', () {
    setUp(() => env = _Env());

    test(
      'each is skipped before anything is written; the rest imports',
      () async {
        final written = <String>[];
        env.hooked.beforeCreateWrite = written.add;
        final unsafe = [
          ZipFixtureEntry('../escape.mp3', _mp3),
          ZipFixtureEntry('a/../../escape2.mp3', _mp3),
          ZipFixtureEntry('/etc/abs.mp3', _mp3),
          ZipFixtureEntry(r'..\win.mp3', _mp3),
          ZipFixtureEntry('C:/drive.mp3', _mp3),
          ZipFixtureEntry('a/./dot.mp3', _mp3),
          ZipFixtureEntry('a//empty.mp3', _mp3),
          ZipFixtureEntry('nul\u0000.mp3', _mp3),
          ZipFixtureEntry('tab\t.mp3', _mp3),
          ZipFixtureEntry('rlo\u202Eevil.mp3', _mp3),
          ZipFixtureEntry([0x66, 0xFF, 0xFE, 0x2E, 0x6D, 0x70, 0x33], _mp3),
          ZipFixtureEntry.symlink('link.mp3', '/etc/passwd'),
        ];
        final result = await env.import(
          env.zip('Book.zip', [ZipFixtureEntry('ok.mp3', _mp3), ...unsafe]),
        );

        expect(result.summary.imported, hasLength(1));
        expect(result.skippedEntries, hasLength(unsafe.length));
        expect(result.skippedEntries.last.reason, ZipEntrySkipReason.link);
        expect(result.skippedNote, '${unsafe.length} entries were skipped');
        expect(
          result.skippedEntries.first.reason,
          ZipEntrySkipReason.unsafePath,
        );
        expect(written.where((p) => p.endsWith('.mp3')), hasLength(1));
        expect(env.strayInputs(), isEmpty);
        expect(
          File('${env.root.parent.path}/escape.mp3').existsSync(),
          isFalse,
        );
      },
    );

    test('names equal ignoring case or accents keep only the first', () async {
      final result = await env.import(
        env.zip('Book.zip', [
          ZipFixtureEntry('Track.mp3', _mp3),
          ZipFixtureEntry('track.MP3', _mp3),
          ZipFixtureEntry('caf\u00e9.mp3', _mp3),
          ZipFixtureEntry('cafe\u0301.mp3', _mp3),
          ZipFixtureEntry('x.mp3', _mp3),
          ZipFixtureEntry('x.mp3/inner.mp3', _mp3),
        ]),
      );
      expect(result.summary.imported, hasLength(1));
      expect(
        [for (final s in result.skippedEntries) s.name],
        ['track.MP3', 'cafe\u0301.mp3', 'x.mp3/inner.mp3'],
      );
      expect(result.skippedEntries.map((s) => s.reason).toSet(), {
        ZipEntrySkipReason.duplicateName,
      });
      expect(result.skippedNote, '3 entries were skipped');
    });

    test(
      'a local header that names another file refuses the archive',
      () async {
        final result = await env.import(
          env.zip('Book.zip', [
            ZipFixtureEntry('ok.mp3', _mp3, localName: '../evil.mp3'),
          ]),
        );
        expect(
          result.summary.rejected.single.reason,
          RejectionReason.unreadableArchive,
        );
        expect(result.extractionStarted, isFalse);
        expect(env.rootFiles(), isEmpty);
      },
    );
  });

  group('unreadable archives', () {
    setUp(() => env = _Env());

    Future<void> expectUnreadable(
      String path, {
      bool started = false,
      RejectionReason reason = RejectionReason.unreadableArchive,
    }) async {
      final result = await env.import(path);
      final name = path.substring(path.lastIndexOf('/') + 1);
      expect(result.summary.imported, isEmpty);
      expect(result.summary.rejected, [
        RejectedFile(fileName: name, reason: reason, requestIndex: 0),
      ]);
      expect(result.extractionStarted, started);
      expect(env.rootFiles(), isEmpty, reason: 'nothing left behind');
      expect(env.stagingExists, isFalse);
      expect(await env.repo.listChildren(null), isEmpty);
    }

    test('not a zip', () async {
      await expectUnreadable(env.raw('notes.zip', 'just text'.codeUnits));
    });

    test('an empty file', () async {
      await expectUnreadable(env.raw('empty.zip', const []));
    });

    test('truncated', () async {
      final bytes = buildZip(_mp3s(3));
      await expectUnreadable(
        env.raw('cut.zip', bytes.sublist(0, bytes.length ~/ 2)),
      );
    });

    test('corrupt data after the first file was extracted', () async {
      var extracted = 0;
      env.hooked.beforeCreateWrite = (_) => extracted++;
      await expectUnreadable(
        env.zip('broken.zip', [
          ZipFixtureEntry('01.mp3', _mp3),
          ZipFixtureEntry('02.mp3', _mp3, corruptData: true),
        ]),
        started: true,
      );
      expect(extracted, 2, reason: 'the first file was written, then removed');
    });

    test('a stored file whose CRC does not match', () async {
      await expectUnreadable(
        env.zip('crc.zip', [
          ZipFixtureEntry('01.mp3', _mp3, method: 0, corruptData: true),
        ]),
        started: true,
      );
    });

    test('password protected', () async {
      await expectUnreadable(
        env.zip('secret.zip', [ZipFixtureEntry('01.mp3', _mp3, flags: 1)]),
      );
    });

    test('AES encrypted', () async {
      await expectUnreadable(
        env.zip('aes.zip', [ZipFixtureEntry('01.mp3', _mp3, method: 99)]),
      );
    });

    test('an unsupported compression method', () async {
      await expectUnreadable(
        env.zip('bzip.zip', [ZipFixtureEntry('01.mp3', _mp3, method: 12)]),
      );
    });

    test('zip64 sizes', () async {
      await expectUnreadable(
        env.zip('z64.zip', [
          ZipFixtureEntry('01.mp3', _mp3, method: 0, declaredSize: 0xFFFFFFFF),
        ]),
      );
    });

    test('two entries sharing their data', () async {
      await expectUnreadable(env.raw('overlap.zip', buildOverlappingZip(_mp3)));
    });

    test('no audio at all', () async {
      await expectUnreadable(
        env.zip('docs.zip', [ZipFixtureEntry('a.txt', 'x'.codeUnits)]),
        reason: RejectionReason.noAudioFound,
      );
    });
  });

  group('zip bombs and limits', () {
    test('a file that expands far more than audio does is refused', () async {
      env = _Env();
      await _expectTooLarge(
        env,
        env.zip('bomb.zip', [
          ZipFixtureEntry('01.mp3', Uint8List(20 * 1024 * 1024)),
        ]),
      );
    });

    test(
      'a file that inflates past its declared size stops at the size',
      () async {
        env = _Env();
        var written = 0;
        env.hooked.beforeWrite = (path, offset, length) => written += length;
        final result = await env.import(
          env.zip('liar.zip', [
            ZipFixtureEntry(
              '01.mp3',
              Uint8List(4 * 1024 * 1024),
              declaredSize: 1000,
            ),
          ]),
        );
        expect(
          result.summary.rejected.single.reason,
          RejectionReason.unreadableArchive,
        );
        expect(written, lessThanOrEqualTo(1000));
        expect(env.rootFiles(), isEmpty);
        expect(env.largestSlice, lessThanOrEqualTo(zipInflateSliceSize));
        expect(
          env.largestOutput,
          lessThanOrEqualTo(zipInflateSliceSize * 1032),
        );
      },
    );

    test('too many entries', () async {
      env = _Env(limits: const ZipImportLimits(maxEntries: 3));
      await _expectTooLarge(env, env.zip('many.zip', _mp3s(4)));
    });

    test('one entry over the size limit', () async {
      env = _Env(limits: const ZipImportLimits(maxEntryBytes: 1000));
      await _expectTooLarge(env, env.zip('big.zip', _mp3s(1)));
    });

    test('everything together over the total limit', () async {
      env = _Env(limits: ZipImportLimits(maxTotalBytes: _mp3.length * 2));
      await _expectTooLarge(env, env.zip('big.zip', _mp3s(3)));
    });
  });

  group('free space', () {
    test(
      'too little: nothing is extracted and the shortfall is told',
      () async {
        env = _Env(free: 1000000000);
        final zip = SparseZip({'01.mp3': 1000000000, '02.mp3': 1000000000});
        final result = await env.importer.importZip(zip.source);

        expect(result.extractionStarted, isFalse);
        expect(result.spaceShortfall!.requiredBytes, 2000000000);
        expect(result.spaceShortfall!.missingBytes, 1000000000);
        expect(result.spaceShortfall!.message, '1 GB more space is needed');
        expect(
          result.summary.rejected.single.reason,
          RejectionReason.storageFull,
        );
        expect(zip.bytesRead, lessThan(200 * 1024), reason: 'headers only');
        expect(env.rootFiles(), isEmpty);
        expect(env.stagingExists, isFalse);
      },
    );

    test('a 3 GB extraction on 1 GB free is refused and the shortfall is '
        'told', () async {
      env = _Env(free: 1000000000);
      final zip = SparseZip({'book.m4b': 3000000000});
      final result = await env.importer.importZip(zip.source);

      expect(result.extractionStarted, isFalse);
      expect(result.spaceShortfall!.requiredBytes, 3000000000);
      expect(result.spaceShortfall!.missingBytes, 2000000000);
      expect(result.spaceShortfall!.message, '2 GB more space is needed');
      expect(zip.bytesRead, lessThan(200 * 1024), reason: 'headers only');
      expect(env.rootFiles(), isEmpty);
    });

    test('enough: the import runs', () async {
      env = _Env(free: _mp3.length * 2);
      final result = await env.import(env.zip('Book.zip', _mp3s(2)));
      expect(result.summary.imported, hasLength(1));
    });

    test('unknown free space does not block the import', () async {
      env = _Env();
      final result = await env.import(env.zip('Book.zip', _mp3s(1)));
      expect(result.summary.imported, hasLength(1));
    });

    test('a full disk while extracting removes the partial output', () async {
      env = _Env();
      env.hooked.beforeWrite = (path, offset, length) {
        if (path.endsWith('02.mp3')) {
          throw const ImportIoException(ImportIoErrorKind.storageFull, 'full');
        }
      };
      final result = await env.import(env.zip('Book.zip', _mp3s(3)));
      expect(
        result.summary.rejected.single.reason,
        RejectionReason.storageFull,
      );
      expect(result.extractionStarted, isTrue);
      expect(env.rootFiles(), isEmpty);
      expect(env.stagingExists, isFalse);
    });

    test('sizes are shown as the storage settings show them', () {
      env = _Env();
      expect(formatStorageSize(1000000000), '1 GB');
      expect(formatStorageSize(1500000000), '1.5 GB');
      expect(formatStorageSize(300000000), '300 MB');
      expect(formatStorageSize(12000), '12 KB');
    });
  });

  group('cancel and leftovers', () {
    setUp(() => env = _Env());

    test('cancel while extracting removes what was extracted', () async {
      final token = ImportCancelToken();
      final result = await env.import(
        env.zip('Book.zip', _mp3s(5)),
        token: token,
        onExtract: (done, total) {
          if (done > 0) token.cancel();
        },
      );
      expect(result.summary.cancelled, isTrue);
      expect(result.summary.notAttempted, ['Book.zip']);
      expect(env.rootFiles(), isEmpty);
      expect(await env.repo.listChildren(null), isEmpty);
    });

    test('a missing archive is reported by name', () async {
      final result = await env.import('${env.input.path}/gone.zip');
      expect(result.summary.rejected, [
        const RejectedFile(
          fileName: 'gone.zip',
          reason: RejectionReason.fileMissing,
          requestIndex: 0,
        ),
      ]);
    });

    test('stale staging left by a crash is removed on start', () async {
      final stale = File(
        '${env.root.path}/${ZipImportLayout.stagingDirectory}/x/Book/01.mp3',
      )..createSync(recursive: true);
      await env.importer.cleanUpStaleStaging();
      expect(stale.existsSync(), isFalse);
      expect(env.stagingExists, isFalse);
    });
  });
}

Future<void> _expectTooLarge(_Env env, String path) async {
  final result = await env.import(path);
  expect(
    result.summary.rejected.single.reason,
    RejectionReason.archiveTooLarge,
  );
  expect(result.extractionStarted, isFalse);
  expect(env.rootFiles(), isEmpty);
}
