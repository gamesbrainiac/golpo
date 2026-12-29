@Tags(['security'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/epub_hostile_corpus.dart';
import '../support/import_test_file_systems.dart';
import '../support/zip_fixtures.dart';

const _staging = '/storage/.golpo-text-staging/job1';

final _corpus = hostileEpubCorpus();

/// Runs the guard on [bytes] over an in-memory file system that records
/// every path it is asked to change.
Future<({EpubArchiveResult result, RecordingImportFileSystem fs})> _guard(
  List<int> bytes, {
  int? capacityBytes,
}) async {
  final memory = MemoryImportFileSystem(capacityBytes: capacityBytes)
    ..addFile('/picked/book.epub', bytes);
  final fs = RecordingImportFileSystem(memory);
  final result = await EpubArchiveGuard(
    fileSystem: fs,
    inflater: createIoZipInflater,
  ).extract(archivePath: '/picked/book.epub', stagingDirectory: _staging);
  return (result: result, fs: fs);
}

void _expectInsideStaging(RecordingImportFileSystem fs) {
  for (final path in fs.changedPaths) {
    expect(
      path == _staging || path.startsWith('$_staging/'),
      isTrue,
      reason: 'changed $path outside staging',
    );
  }
}

Future<void> _expectStagingEmpty(RecordingImportFileSystem fs) async {
  expect(await fs.list(_staging), isEmpty);
  expect(fs.inner.filesUnder(_staging), isEmpty);
}

EpubArchiveRefused _refused(EpubArchiveResult result) {
  expect(result, isA<EpubArchiveRefused>(), reason: 'accepted: $result');
  return result as EpubArchiveRefused;
}

EpubArchiveStaged _staged(EpubArchiveResult result) {
  expect(result, isA<EpubArchiveStaged>(), reason: 'refused: $result');
  return result as EpubArchiveStaged;
}

void main() {
  group('valid archives', () {
    test('a minimal EPUB stages exactly its allowlisted files', () async {
      final run = await _guard(minimalEpub());
      final staged = _staged(run.result);
      expect(staged.files.map((f) => f.name), minimalEpubNames);
      for (final f in staged.files) {
        expect(f.path, '$_staging/${f.name}');
        expect(run.fs.inner.lengthOf(f.path), f.sizeBytes);
      }
      expect(staged.skipped, isEmpty);
      _expectInsideStaging(run.fs);
    });

    test('entries written with data descriptors pass', () async {
      final bytes = zeroLocalSizes(buildZip(minimalEpubEntries(flags: 0x08)));
      final staged = _staged((await _guard(bytes)).result);
      expect(staged.files.map((f) => f.name), minimalEpubNames);
    });

    test('entries off the allowlist are skipped, never written', () async {
      final run = await _guard(
        minimalEpub([
          ZipFixtureEntry('OEBPS/script.js', utf8.encode('alert(1)')),
          ZipFixtureEntry('OEBPS/run.exe', const [0x4D, 0x5A, 0, 0]),
          ZipFixtureEntry('OEBPS/fonts/serif.ttf', const [0, 1, 0, 0]),
          ZipFixtureEntry('OEBPS/images/map.svg', utf8.encode('<svg/>')),
          ZipFixtureEntry('OEBPS/audio/intro.mp3', const [0xFF, 0xFB]),
          ZipFixtureEntry('META-INF/calibre_bookmarks.txt', const [0x41]),
          ZipFixtureEntry('META-INF/extra.xml', utf8.encode('<x/>')),
          ZipFixtureEntry('__MACOSX/OEBPS/._nav.xhtml', const [0, 5]),
          ZipFixtureEntry('OEBPS/.hidden.xhtml', utf8.encode('<html/>')),
          ZipFixtureEntry('OEBPS/mimetype', utf8.encode('x')),
          ZipFixtureEntry('OEBPS/images/cover.jpg', const [0xFF, 0xD8, 0xFF]),
          ZipFixtureEntry('META-INF/encryption.xml', utf8.encode('<e/>')),
        ]),
      );
      final staged = _staged(run.result);
      expect(staged.files.map((f) => f.name), [
        ...minimalEpubNames,
        'OEBPS/images/cover.jpg',
        'META-INF/encryption.xml',
      ]);
      expect(staged.skipped, hasLength(10));
      for (final path in run.fs.changedPaths) {
        expect(path, isNot(contains('script.js')));
        expect(path, isNot(contains('.exe')));
        expect(path, isNot(contains('__MACOSX')));
      }
    });

    test('the sample-book.epub fixture stages on a real disk', () async {
      final temp = await Directory.systemTemp.createTemp('txt104-guard-');
      addTearDown(() => temp.delete(recursive: true));
      final root = await temp.resolveSymbolicLinks();
      final staging = '$root/staging';
      const guard = EpubArchiveGuard(
        fileSystem: IoImportFileSystem(),
        inflater: createIoZipInflater,
      );
      final result = await guard.extract(
        archivePath:
            '${findRepoRoot().path}/packages/golpo_core/test/fixtures/'
            'companion/sample-book.epub',
        stagingDirectory: staging,
      );
      final staged = _staged(result);
      expect(staged.files.map((f) => f.name), [
        'mimetype',
        'META-INF/container.xml',
        'OEBPS/nav.xhtml',
        'OEBPS/chapter1.xhtml',
        'OEBPS/chapter2.xhtml',
        'OEBPS/content.opf',
      ]);
      expect(
        File('$staging/mimetype').readAsStringSync(),
        'application/epub+zip',
      );
      expect(
        File('$staging/META-INF/container.xml').readAsStringSync(),
        contains('rootfile'),
      );
      for (final f in staged.files) {
        expect(File(f.path).lengthSync(), f.sizeBytes);
      }
      // Nothing beside the staging directory was created.
      expect(temp.listSync().map((e) => e.path.split('/').last), ['staging']);
    });

    test('an archive of exactly 10,000 entries is within the limit', () async {
      final bytes = minimalEpub([
        for (var i = 0; i < 10000 - 8; i++)
          ZipFixtureEntry('extra/f$i.bin', const [], method: 0),
      ]);
      final staged = _staged((await _guard(bytes)).result);
      expect(staged.skipped, hasLength(10000 - 8));
    });
  });

  group('hostile corpus', () {
    for (final hostile in _corpus) {
      test('$hostile is refused as ${hostile.problem.name}', () async {
        final run = await _guard(hostile.bytes);
        final refused = _refused(run.result);
        expect(refused.problem, hostile.problem, reason: refused.detail);
        expect(refused.reason, hostile.problem.refusal);
        await _expectStagingEmpty(run.fs);
        _expectInsideStaging(run.fs);
      });
    }

    test('unsafe and limit refusals say "This file looks unsafe"', () {
      for (final p in EpubArchiveProblem.values) {
        if (p.refusal == TextRefusal.unsafe ||
            p.refusal == TextRefusal.archiveLimits) {
          expect(p.refusal.message, 'This file looks unsafe');
          expect(p.refusal.messageKey, 'companionText.unsafeFile');
        }
      }
      expect(EpubArchiveProblem.unsafeName.refusal, TextRefusal.unsafe);
      expect(
        EpubArchiveProblem.expansionTooLarge.refusal,
        TextRefusal.archiveLimits,
      );
    });

    test('the path traversal entry writes nothing at all', () async {
      final run = await _guard(epubWithEntryNamed('../../x.xhtml'));
      expect(_refused(run.result).bytesWritten, 0);
      expect(run.fs.inner.writeCalls, 0);
      expect(run.fs.changedPaths, [_staging]);
    });

    test('a declared bomb is refused before anything is inflated', () async {
      final run = await _guard(epubDeclaringExpansion(400));
      expect(_refused(run.result).bytesWritten, 0);
      expect(run.fs.inner.writeCalls, 0);
    });

    test('a lying entry stops at its declared size', () async {
      final run = await _guard(
        minimalEpub([
          ZipFixtureEntry(
            'OEBPS/liar.xhtml',
            Uint8List(40 * 1024 * 1024),
            declaredSize: 100 * 1024,
          ),
        ]),
      );
      final refused = _refused(run.result);
      expect(refused.problem, EpubArchiveProblem.largerThanDeclared);
      final minimal = _minimalBytes();
      expect(refused.bytesWritten, lessThanOrEqualTo(minimal + 100 * 1024));
      expect(run.fs.inner.maxWriteLength, lessThanOrEqualTo(9 * 1024 * 1024));
      await _expectStagingEmpty(run.fs);
    });

    test('a refusal after files were staged removes them all', () async {
      final run = await _guard(
        minimalEpub([
          ZipFixtureEntry(
            'OEBPS/zz.xhtml',
            utf8.encode('<html>${'y' * 100}</html>'),
            method: 0,
            corruptData: true,
          ),
        ]),
      );
      final refused = _refused(run.result);
      expect(refused.problem, EpubArchiveProblem.checksumMismatch);
      expect(refused.bytesWritten, greaterThan(0));
      expect(
        run.fs.changedPaths.where((p) => p.endsWith('chapter1.xhtml')),
        isNotEmpty,
      );
      await _expectStagingEmpty(run.fs);
      _expectInsideStaging(run.fs);
    });

    test('running out of space refuses and removes the staged files', () async {
      final run = await _guard(minimalEpub(), capacityBytes: 600);
      final refused = _refused(run.result);
      expect(refused.problem, EpubArchiveProblem.writeFailed);
      await _expectStagingEmpty(run.fs);
    });

    test('the 10,001-entry archive is refused in bounded time', () async {
      final bytes = _corpus
          .firstWhere((h) => h.problem == EpubArchiveProblem.tooManyEntries)
          .bytes;
      final watch = Stopwatch()..start();
      final run = await _guard(bytes);
      watch.stop();
      expect(_refused(run.result).problem, EpubArchiveProblem.tooManyEntries);
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 2))));
      // Only the end record's tail was read, not the directory.
      expect(
        run.fs.inner.bytesRead['/picked/book.epub'],
        lessThanOrEqualTo(22 + 0xFFFF),
      );
    });

    test('the corpus files are small', () {
      for (final hostile in _corpus) {
        expect(
          hostile.bytes.length,
          lessThan(2 * 1024 * 1024),
          reason: hostile.label,
        );
      }
    });
  });

  group('file level', () {
    test('a missing archive is unreadable', () async {
      final fs = RecordingImportFileSystem(MemoryImportFileSystem());
      final result = await EpubArchiveGuard(
        fileSystem: fs,
        inflater: createIoZipInflater,
      ).extract(archivePath: '/none.epub', stagingDirectory: _staging);
      expect(_refused(result).problem, EpubArchiveProblem.missing);
    });

    test('an archive over 100 MB is refused unread', () async {
      final memory = MemoryImportFileSystem()
        ..addGeneratedFile('/big.epub', CompanionTextLimits.maxFileBytes + 1);
      final result = await EpubArchiveGuard(
        fileSystem: memory,
        inflater: createIoZipInflater,
      ).extract(archivePath: '/big.epub', stagingDirectory: _staging);
      expect(_refused(result).problem, EpubArchiveProblem.fileTooLarge);
      expect(memory.bytesRead['/big.epub'], isNull);
    });

    test('an empty archive is refused', () async {
      final run = await _guard(const []);
      expect(_refused(run.result).problem, EpubArchiveProblem.empty);
    });

    test('a staging directory that is not empty is a caller error', () async {
      final memory = MemoryImportFileSystem()
        ..addFile('/picked/book.epub', minimalEpub())
        ..addFile('$_staging/keep.txt', const [1]);
      final guard = EpubArchiveGuard(
        fileSystem: memory,
        inflater: createIoZipInflater,
      );
      await expectLater(
        guard.extract(
          archivePath: '/picked/book.epub',
          stagingDirectory: _staging,
        ),
        throwsArgumentError,
      );
      expect(memory.filesUnder(_staging), ['$_staging/keep.txt']);
    });

    test('a relative or dotted staging path is a caller error', () async {
      final guard = EpubArchiveGuard(
        fileSystem: MemoryImportFileSystem(),
        inflater: createIoZipInflater,
      );
      for (final bad in ['staging', '/a/../b', '/a/./b', '/a//b', '/']) {
        await expectLater(
          guard.extract(archivePath: '/x.epub', stagingDirectory: bad),
          throwsArgumentError,
          reason: bad,
        );
      }
    });
  });

  group('fuzz', () {
    test(
      'mutated valid archives never throw or write outside staging',
      () async {
        final base = minimalEpub([
          ZipFixtureEntry('OEBPS/images/cover.png', List.filled(3000, 7)),
        ]);
        final random = Random(104);
        var accepted = 0;
        for (var i = 0; i < 400; i++) {
          final bytes = _mutate(base, random);
          final run = await _guard(bytes);
          _expectInsideStaging(run.fs);
          switch (run.result) {
            case EpubArchiveRefused():
              await _expectStagingEmpty(run.fs);
            case EpubArchiveStaged(:final files):
              accepted++;
              for (final f in files) {
                expect(f.path.startsWith('$_staging/'), isTrue);
                expect(
                  f.sizeBytes,
                  lessThanOrEqualTo(CompanionTextLimits.maxArchiveEntryBytes),
                );
              }
          }
        }
        // Every byte is covered by a header check or a CRC, so most
        // mutations are refused.
        expect(accepted, lessThan(400));
      },
    );
  });
}

int _minimalBytes() =>
    minimalEpubEntries().fold(0, (s, e) => s + e.data.length);

Uint8List _mutate(Uint8List base, Random random) {
  final bytes = Uint8List.fromList(base);
  switch (random.nextInt(5)) {
    case 0:
      for (var n = 1 + random.nextInt(8); n > 0; n--) {
        bytes[random.nextInt(bytes.length)] = random.nextInt(256);
      }
      return bytes;
    case 1:
      return Uint8List.sublistView(bytes, 0, random.nextInt(bytes.length));
    case 2:
      final at = random.nextInt(bytes.length - 4);
      final value = [
        0,
        0xFFFFFFFF,
        0x7FFFFFFF,
        0xFFFF,
        1 << 30,
      ][random.nextInt(5)];
      ByteData.sublistView(bytes).setUint32(at, value, Endian.little);
      return bytes;
    case 3:
      final at = random.nextInt(bytes.length);
      return Uint8List.fromList([
        ...bytes.sublist(0, at),
        for (var n = random.nextInt(16); n > 0; n--) random.nextInt(256),
        ...bytes.sublist(at),
      ]);
    default:
      final at = random.nextInt(bytes.length);
      final end = min(bytes.length, at + 1 + random.nextInt(16));
      return Uint8List.fromList([
        ...bytes.sublist(0, at),
        ...bytes.sublist(end),
      ]);
  }
}
