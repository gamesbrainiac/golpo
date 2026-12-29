// Tests of the companion text ingest pipeline (add-companion-texts task 1.7):
// every stage's failure, cancel before, during and after conversion, and no
// space, each ending with staging empty and nothing committed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/drm_fixtures.dart';
import '../support/epub_hostile_corpus.dart';
import '../support/import_test_file_systems.dart';

/// What the fake converter does when called.
enum _Mode { ok, zeroChapters, refuse, throws, storageFull, wait, loop }

/// A converter that writes one JSON file per chapter into the cache
/// directory, or misbehaves as [mode] says.
final class _FakeConverter implements TextConverter {
  _Mode mode = _Mode.ok;
  final int chapters = 2;
  final requests = <TextConversionRequest>[];
  final release = Completer<void>();
  final entered = Completer<void>();
  void Function()? onEnter;
  var sawCancel = false;

  /// Completes when the looping converter has seen the cancel.
  final cancelSeen = Completer<void>();

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    requests.add(request);
    if (!entered.isCompleted) entered.complete();
    onEnter?.call();
    if (mode == _Mode.loop) {
      // Writes nothing, before or after the stop: the in-process worker
      // returns as soon as the budget runs out and the pipeline then deletes
      // staging, so a write still in flight would race that delete. What
      // staging holds to clean up is the copied original.
      while (!isCancelled()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      sawCancel = true;
      cancelSeen.complete();
      return const TextConversionRefused(TextRefusal.corrupt, 'stopped');
    }
    // Something lands in the cache before any failure, so cleanup is real.
    await _writeFile(fileSystem, '${request.cacheDirectory}/0.json', '[]');
    switch (mode) {
      case _Mode.ok:
        break;
      case _Mode.zeroChapters:
        return const TextConverted(chapterCount: 0, convertedVersion: 1);
      case _Mode.refuse:
        return const TextConversionRefused(TextRefusal.corrupt, 'bad markup');
      case _Mode.throws:
        throw const FormatException('broken XHTML');
      case _Mode.storageFull:
        throw const ImportIoException(
          ImportIoErrorKind.storageFull,
          'No space left on device',
        );
      case _Mode.wait:
        await release.future;
        sawCancel = isCancelled();
      case _Mode.loop:
        break; // returned above
    }
    for (var i = 1; i < chapters; i++) {
      await _writeFile(fileSystem, '${request.cacheDirectory}/$i.json', '[]');
      onProgress?.call(i / chapters);
    }
    onProgress?.call(1);
    return TextConverted(
      chapterCount: chapters,
      convertedVersion: 3,
      title: 'The Sample',
      authors: 'A. Writer',
      language: 'en',
    );
  }
}

Future<void> _writeFile(ImportFileSystem fs, String path, String text) async {
  final bytes = Uint8List.fromList(utf8.encode(text));
  final w = await fs.createWrite(path);
  await w.write(bytes, bytes.length);
  await w.close();
}

/// A worker that cancels [token] after the inner worker finished, to test a
/// cancel that arrives after conversion and before the commit.
final class _CancelAfterWorker implements TextIngestWorker {
  _CancelAfterWorker(this.inner, this.token);
  final TextIngestWorker inner;
  final ImportCancelToken token;

  @override
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) async {
    final result = await inner.prepare(
      job,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    token.cancel();
    return result;
  }
}

/// A source whose bytes must never be read.
final class _UnopenableSource implements TextIngestSource {
  const _UnopenableSource(this.sizeBytes);

  @override
  final int sizeBytes;

  @override
  String get displayName => 'big.epub';

  @override
  Future<ChunkReader> open(ImportFileSystem fileSystem) =>
      throw StateError('the source was opened');
}

late Directory _tmp;
late String _root;
late HookedFileSystem _fs;
late _FakeConverter _converter;

final _sampleEpub = File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
  'sample-book.epub',
).readAsBytesSync();

String get _staging => '$_root/${TextIngestLayout.stagingDirectory}';
String get _texts => '$_root/${TextIngestLayout.textsDirectory}';

TextIngestPipeline _pipeline({
  TextIngestWorker? worker,
  FreeSpaceProbe? free,
  Duration parseTimeout = CompanionTextLimits.parseTimeout,
  int chunkSize = defaultCopyChunkSize,
}) => TextIngestPipeline(
  fileSystem: _fs,
  storageRoot: FixedStorageRoot(_root),
  worker:
      worker ??
      InProcessTextIngestWorker(
        fileSystem: _fs,
        inflater: createIoZipInflater,
        converter: _converter,
      ),
  freeSpaceBytes: free,
  parseTimeout: parseTimeout,
  chunkSize: chunkSize,
);

Future<TextFileSource> _pick(String name, List<int> bytes) async {
  final path = '${_tmp.path}/picked/$name';
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  return (await TextFileSource.stat(_fs, path))!;
}

List<String> _filesBelow(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const [];
  return [
    for (final e in d.listSync(recursive: true))
      if (e is File) e.path.substring(dir.length + 1),
  ]..sort();
}

/// Staging is empty and no text directory exists.
void _expectNothingStored() {
  expect(_filesBelow(_staging), isEmpty, reason: 'staging is not empty');
  final staging = Directory(_staging);
  if (staging.existsSync()) expect(staging.listSync(), isEmpty);
  final texts = Directory(_texts);
  if (texts.existsSync()) expect(texts.listSync(), isEmpty);
}

T _is<T>(TextIngestOutcome outcome) {
  expect(outcome, isA<T>());
  return outcome as T;
}

void _expectRefused(
  TextIngestOutcome outcome,
  TextRefusal reason,
  TextIngestStage stage,
) {
  final refused = _is<TextIngestRefused>(outcome);
  expect(refused.reason, reason, reason: refused.detail);
  expect(refused.stage, stage);
  _expectNothingStored();
}

void main() {
  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('ingest_pipeline_test');
    _root = '${_tmp.path}/storage';
    Directory(_root).createSync();
    _fs = HookedFileSystem(const IoImportFileSystem());
    _converter = _FakeConverter();
  });
  tearDown(() => _tmp.deleteSync(recursive: true));

  group('success', () {
    test('an EPUB is staged, validated, converted and committed', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final committed = <IngestedText>[];
      final outcome = await _pipeline().ingest(
        source,
        onCommit: (text) {
          // The files are in place when the rows are written.
          expect(_filesBelow('$_texts/${text.textId}'), [
            TextIngestLayout.inProgressMarker,
            'chapters/0.json',
            'chapters/1.json',
            'original.epub',
          ]);
          committed.add(text);
        },
      );
      final text = _is<TextIngestSucceeded>(outcome).text;
      expect(committed, [same(text)]);
      expect(text.format, TextFormat.epub);
      expect(text.title, 'The Sample');
      expect(text.authors, 'A. Writer');
      expect(text.language, 'en');
      expect(text.convertedVersion, 3);
      expect(text.chapterCount, 2);
      expect(text.cacheBytes, 4);
      expect(text.sizeBytes, _sampleEpub.length);
      expect(text.sha256, sha256.convert(_sampleEpub).toString());
      expect(text.original.value, 'Texts/${text.textId}/original.epub');
      expect(_filesBelow('$_texts/${text.textId}'), [
        'chapters/0.json',
        'chapters/1.json',
        'original.epub',
      ]);
      expect(
        File('$_texts/${text.textId}/original.epub').readAsBytesSync(),
        _sampleEpub,
      );
      expect(_filesBelow(_staging), isEmpty);
      // The converter read the guard's entries, not the archive.
      final request = _converter.requests.single;
      expect(request.format, TextFormat.epub);
      expect(request.epub!.files.map((f) => f.name), contains('mimetype'));
      expect(request.text, isNull);
    });

    test('the format comes from the content, not the name', () async {
      final source = await _pick('book.txt', _sampleEpub);
      final text = _is<TextIngestSucceeded>(await _pipeline().ingest(source))
          .text;
      expect(text.format, TextFormat.epub);
      expect(text.displayName, 'book.txt');
    });

    test('a TXT file is decoded and handed over as text', () async {
      final source = await _pick('notes.txt', utf8.encode('Chapter 1\n\ncafé'));
      final text = _is<TextIngestSucceeded>(await _pipeline().ingest(source))
          .text;
      expect(text.format, TextFormat.txt);
      expect(_converter.requests.single.text!.text, contains('café'));
      expect(_converter.requests.single.epub, isNull);
      expect(File('$_texts/${text.textId}/original.txt').existsSync(), isTrue);
    });

    test('a DRM-free MOBI is accepted', () async {
      final source = await _pick('book.mobi', mobiFile());
      final text = _is<TextIngestSucceeded>(await _pipeline().ingest(source))
          .text;
      expect(text.format, TextFormat.mobi);
    }, tags: 'security');

    test('the original file is neither moved nor changed', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      await _pipeline().ingest(source);
      expect(File(source.path).readAsBytesSync(), _sampleEpub);
    });

    test('without a title the file name is used', () async {
      final source = await _pick('My Book.mobi', mobiFile());
      final converter = _ConverterWithoutTitle();
      final text = _is<TextIngestSucceeded>(
        await _pipeline(
          worker: InProcessTextIngestWorker(
            fileSystem: _fs,
            inflater: createIoZipInflater,
            converter: converter,
          ),
        ).ingest(source),
      ).text;
      expect(text.title, 'My Book');
    }, tags: 'security');

    test(
      'progress runs through the stages and ends with the outcome',
      () async {
        final source = await _pick('Dracula.epub', _sampleEpub);
        final task = _pipeline(chunkSize: 1024).start(source);
        final events = await task.events.toList();
        final outcome = await task.outcome;
        expect(events.last, isA<TextIngestFinished>());
        expect((events.last as TextIngestFinished).outcome, same(outcome));
        final progress = [
          for (final e in events)
            if (e is TextIngestProgressed) e.progress,
        ];
        final stages = <TextIngestStage>[];
        for (final p in progress) {
          if (stages.isEmpty || stages.last != p.stage) stages.add(p.stage);
        }
        expect(stages, TextIngestStage.values);
        final copied = [
          for (final p in progress)
            if (p.bytesDone != null) p.bytesDone!,
        ];
        expect(copied.first, 0);
        expect(copied.last, _sampleEpub.length);
        expect(
          progress.where((p) => p.bytesTotal != null).map((p) => p.bytesTotal),
          everyElement(_sampleEpub.length),
        );
        // The fake reports 1 itself; the worker holds a converter's reports
        // below 1 and reports 1 once the conversion succeeded.
        expect([for (final p in progress) ?p.fraction], [0.5, 0.99, 1.0]);
      },
    );
  });

  group('refusals leave nothing stored', () {
    test('a file over 100 MB is refused before it is opened', () async {
      final outcome = await _pipeline().ingest(
        const _UnopenableSource(CompanionTextLimits.maxFileBytes + 1),
      );
      _expectRefused(
        outcome,
        TextRefusal.tooLarge,
        TextIngestStage.checkingSpace,
      );
      expect(
        (outcome as TextIngestRefused).message,
        'This file is too large to link (limit 104.9 MB)',
      );
      expect(Directory(_staging).existsSync(), isFalse);
    });

    test('an empty file is refused', () async {
      _expectRefused(
        await _pipeline().ingest(const _UnopenableSource(0)),
        TextRefusal.empty,
        TextIngestStage.checkingSpace,
      );
    });

    test('a missing source is unreadable', () async {
      final source = await _pick('gone.epub', _sampleEpub);
      File(source.path).deleteSync();
      _expectRefused(
        await _pipeline().ingest(source),
        TextRefusal.unreadable,
        TextIngestStage.copying,
      );
    });

    test('a read error while copying is unreadable', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      _fs.beforeRead = (path, chunk) {
        if (path == source.path && chunk == 1) {
          throw const ImportIoException(ImportIoErrorKind.other, 'I/O error');
        }
      };
      _expectRefused(
        await _pipeline(chunkSize: 1024).ingest(source),
        TextRefusal.unreadable,
        TextIngestStage.copying,
      );
    });

    test('a source shorter than announced is unreadable', () async {
      final picked = await _pick('Dracula.epub', _sampleEpub);
      final source = TextFileSource(
        path: picked.path,
        sizeBytes: picked.sizeBytes + 10,
        displayName: picked.displayName,
      );
      _expectRefused(
        await _pipeline().ingest(source),
        TextRefusal.unreadable,
        TextIngestStage.copying,
      );
    });

    test('unknown content is refused at sniffing', () async {
      final bytes = File(
        '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
        'binary-named.txt',
      ).readAsBytesSync();
      final outcome = await _pipeline().ingest(await _pick('a.txt', bytes));
      _expectRefused(outcome, TextRefusal.unknown, TextIngestStage.sniffing);
      expect(_converter.requests, isEmpty);
    });

    test('an unsafe EPUB entry is refused by the archive guard', () async {
      final source = await _pick('evil.epub', epubWithEntryNamed('../x.xhtml'));
      _expectRefused(
        await _pipeline().ingest(source),
        TextRefusal.unsafe,
        TextIngestStage.validating,
      );
      expect(_converter.requests, isEmpty);
    }, tags: 'security');

    test('a DRM-protected EPUB is refused', () async {
      final source = await _pick('drm.epub', epubWithEncryptionXml(adeptXml()));
      final outcome = await _pipeline().ingest(source);
      _expectRefused(
        outcome,
        TextRefusal.drmProtected,
        TextIngestStage.validating,
      );
      expect(_converter.requests, isEmpty);
    }, tags: 'security');

    test('a DRM-protected MOBI is refused', () async {
      final source = await _pick('drm.mobi', mobiFile(encryption: 2));
      _expectRefused(
        await _pipeline().ingest(source),
        TextRefusal.drmProtected,
        TextIngestStage.validating,
      );
    }, tags: 'security');

    test('text that is not readable is refused', () async {
      // Passes the sniffer's 16 KiB prefix check, fails the decoder's
      // control character rule over the whole file.
      final bytes = [...List.filled(20000, 0x61), ...List.filled(1000, 0x01)];
      _expectRefused(
        await _pipeline().ingest(await _pick('x.txt', bytes)),
        TextRefusal.notReadableText,
        TextIngestStage.validating,
      );
    });
  });

  group('converter failures leave nothing stored', () {
    test('no readable chapters is "This book could not be read"', () async {
      _converter.mode = _Mode.zeroChapters;
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
      );
      _expectRefused(outcome, TextRefusal.corrupt, TextIngestStage.converting);
      expect(
        (outcome as TextIngestRefused).message,
        'This book could not be read',
      );
    });

    test('a refusal by the converter is passed on', () async {
      _converter.mode = _Mode.refuse;
      _expectRefused(
        await _pipeline().ingest(await _pick('Dracula.epub', _sampleEpub)),
        TextRefusal.corrupt,
        TextIngestStage.converting,
      );
    });

    test('a converter that throws fails only this book', () async {
      _converter.mode = _Mode.throws;
      _expectRefused(
        await _pipeline().ingest(await _pick('Dracula.epub', _sampleEpub)),
        TextRefusal.corrupt,
        TextIngestStage.converting,
      );
    });

    test('a converter over the parse budget is stopped and refused', () async {
      _converter.mode = _Mode.loop;
      final outcome = await _pipeline(
        parseTimeout: const Duration(milliseconds: 100),
      ).ingest(await _pick('Dracula.epub', _sampleEpub));
      _expectRefused(outcome, TextRefusal.corrupt, TextIngestStage.converting);
      // The converter's loop sees the stop: awaited, with a generous bound.
      await _converter.cancelSeen.future.timeout(const Duration(seconds: 20));
      expect(_converter.sawCancel, isTrue);
    });
  });

  group('no space', () {
    test('free space below the file plus cache estimate is refused before '
        'anything is written', () async {
      final source = await _pick('Dracula.epub', List.filled(2000000, 0x61));
      final outcome = await _pipeline(free: () async => 1000000).ingest(source);
      final noSpace = _is<TextIngestNoSpace>(outcome);
      expect(noSpace.stage, TextIngestStage.checkingSpace);
      expect(
        noSpace.requiredBytes,
        CompanionTextLimits.ingestSpaceEstimateBytes(2000000),
      );
      expect(noSpace.requiredBytes, greaterThan(2000000));
      expect(noSpace.freeBytes, 1000000);
      expect(noSpace.missingBytes, noSpace.requiredBytes - 1000000);
      expect(noSpace.message, endsWith('more space is needed'));
      expect(_fs.opened, isEmpty);
      expect(Directory(_staging).existsSync(), isFalse);
      _expectNothingStored();
    });

    test('enough free space goes ahead', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final outcome = await _pipeline(
        free: () async =>
            CompanionTextLimits.ingestSpaceEstimateBytes(_sampleEpub.length),
      ).ingest(source);
      expect(outcome, isA<TextIngestSucceeded>());
    });

    test('a probe that fails does not block the ingest', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final outcome = await _pipeline(
        free: () async => throw StateError('no statfs'),
      ).ingest(source);
      expect(outcome, isA<TextIngestSucceeded>());
    });

    test('a full device while copying is reported as no space', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      _fs.beforeWrite = (path, written, length) {
        if (path.endsWith(TextStagingLayout.incoming) && written > 0) {
          throw const ImportIoException(
            ImportIoErrorKind.storageFull,
            'No space left on device',
          );
        }
      };
      final outcome = await _pipeline(chunkSize: 1024).ingest(source);
      expect(_is<TextIngestNoSpace>(outcome).stage, TextIngestStage.copying);
      _expectNothingStored();
    });

    test('a full device while converting is reported as no space', () async {
      _converter.mode = _Mode.storageFull;
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
      );
      expect(_is<TextIngestNoSpace>(outcome).stage, TextIngestStage.converting);
      _expectNothingStored();
    });
  });

  group('cancel leaves nothing stored', () {
    test('before the start nothing is read', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final token = ImportCancelToken()..cancel();
      final outcome = await _pipeline().ingest(source, cancelToken: token);
      expect(
        _is<TextIngestCancelled>(outcome).stage,
        TextIngestStage.checkingSpace,
      );
      expect(_fs.opened, isEmpty);
      _expectNothingStored();
    });

    test('during the copy it stops at the next chunk', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final token = ImportCancelToken();
      var reads = 0;
      _fs.beforeRead = (path, chunk) {
        if (path != source.path) return;
        reads++;
        if (chunk == 1) token.cancel();
      };
      final outcome = await _pipeline(chunkSize: 1024)
          .ingest(source, cancelToken: token);
      expect(_is<TextIngestCancelled>(outcome).stage, TextIngestStage.copying);
      expect(reads, 2);
      _expectNothingStored();
    });

    test('before conversion the converter is never called', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final token = ImportCancelToken();
      final task = _pipeline().start(source, cancelToken: token);
      task.events.listen((e) {
        if (e case TextIngestProgressed(:final progress)
            when progress.stage == TextIngestStage.validating) {
          token.cancel();
        }
      });
      final outcome = await task.outcome;
      expect(
        _is<TextIngestCancelled>(outcome).stage,
        TextIngestStage.validating,
      );
      expect(_converter.requests, isEmpty);
      _expectNothingStored();
    });

    test('during conversion the converter sees it and the result is '
        'discarded', () async {
      _converter.mode = _Mode.wait;
      final token = ImportCancelToken();
      final committed = <IngestedText>[];
      final outcome = _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
        cancelToken: token,
        onCommit: committed.add,
      );
      await _converter.entered.future;
      token.cancel();
      _converter.release.complete();
      expect(
        _is<TextIngestCancelled>(await outcome).stage,
        TextIngestStage.converting,
      );
      expect(_converter.sawCancel, isTrue);
      expect(committed, isEmpty);
      _expectNothingStored();
    });

    test(
      'after conversion and before the commit nothing is committed',
      () async {
        final token = ImportCancelToken();
        final committed = <IngestedText>[];
        final worker = _CancelAfterWorker(
          InProcessTextIngestWorker(
            fileSystem: _fs,
            inflater: createIoZipInflater,
            converter: _converter,
          ),
          token,
        );
        final outcome = await _pipeline(worker: worker).ingest(
          await _pick('Dracula.epub', _sampleEpub),
          cancelToken: token,
          onCommit: committed.add,
        );
        expect(_converter.requests, hasLength(1));
        expect(
          _is<TextIngestCancelled>(outcome).stage,
          TextIngestStage.converting,
        );
        expect(committed, isEmpty);
        _expectNothingStored();
      },
    );

    test('once the commit began the ingest completes', () async {
      final token = ImportCancelToken();
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
        cancelToken: token,
        onCommit: (_) => token.cancel(),
      );
      final text = _is<TextIngestSucceeded>(outcome).text;
      expect(File('$_texts/${text.textId}/original.epub').existsSync(), isTrue);
    });
  });

  group('commit failures roll back', () {
    test('a failing row commit removes the moved files', () async {
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
        onCommit: (_) => throw StateError('UNIQUE constraint failed'),
      );
      final failed = _is<TextIngestFailed>(outcome);
      expect(failed.stage, TextIngestStage.committing);
      expect(failed.detail, contains('UNIQUE'));
      _expectNothingStored();
    });

    test('a failing move removes what was moved', () async {
      _fs.beforeRename = (from, to) {
        if (to.endsWith('chapters/1.json')) {
          throw const ImportIoException(ImportIoErrorKind.other, 'EIO');
        }
      };
      final committed = <IngestedText>[];
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
        onCommit: committed.add,
      );
      expect(_is<TextIngestFailed>(outcome).stage, TextIngestStage.committing);
      expect(committed, isEmpty);
      _expectNothingStored();
    });

    test('a full device while committing is reported as no space', () async {
      _fs.beforeCreateWrite = (path) {
        if (path.endsWith(TextIngestLayout.inProgressMarker)) {
          throw const ImportIoException(
            ImportIoErrorKind.storageFull,
            'No space left on device',
          );
        }
      };
      final outcome = await _pipeline().ingest(
        await _pick('Dracula.epub', _sampleEpub),
      );
      expect(_is<TextIngestNoSpace>(outcome).stage, TextIngestStage.committing);
      _expectNothingStored();
    });

    test(
      'a staging write failure while extracting the EPUB fails it',
      () async {
        _fs.beforeCreateWrite = (path) {
          if (path.contains('/${TextStagingLayout.work}/')) {
            throw const ImportIoException(ImportIoErrorKind.other, 'EIO');
          }
        };
        final outcome = await _pipeline().ingest(
          await _pick('Dracula.epub', _sampleEpub),
        );
        expect(
          _is<TextIngestFailed>(outcome).stage,
          TextIngestStage.validating,
        );
        _expectNothingStored();
      },
    );
  });

  group('start-up cleanup', () {
    test(
      'removes staging and uncommitted texts, keeps committed ones',
      () async {
        File('$_staging/old/incoming.part').createSync(recursive: true);
        File('$_texts/lost/${TextIngestLayout.inProgressMarker}')
            .createSync(recursive: true);
        File('$_texts/lost/original.epub').createSync();
        File('$_texts/kept/${TextIngestLayout.inProgressMarker}')
            .createSync(recursive: true);
        File('$_texts/kept/original.epub').createSync();
        File('$_texts/done/original.epub').createSync(recursive: true);
        final report = await _pipeline().cleanUpStale(
          isCommitted: (id) => id == 'kept',
        );
        expect(report.removedStaging, ['.golpo-text-staging/old']);
        expect(report.removedTextDirectories, ['Texts/lost']);
        expect(report.completedTexts, ['kept']);
        expect(Directory(_staging).listSync(), isEmpty);
        expect(_filesBelow(_texts), [
          'done/original.epub',
          'kept/original.epub',
        ]);
      },
    );
  });

  group('worker isolate', () {
    IsolateTextIngestWorker worker(TextConverterFactory converter) =>
        IsolateTextIngestWorker(
          converter: converter,
          cancelGrace: const Duration(milliseconds: 200),
        );

    test('runs the stages in another isolate and commits', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final events = <TextIngestEvent>[];
      final task = _pipeline(worker: worker(_IsolateConverter.new))
          .start(source);
      task.events.listen(events.add);
      final text = _is<TextIngestSucceeded>(await task.outcome).text;
      expect(text.chapterCount, 1);
      expect(text.title, 'From the worker');
      expect(_filesBelow('$_texts/${text.textId}'), [
        'chapters/0.json',
        'original.epub',
      ]);
      expect(
        events.whereType<TextIngestProgressed>().map((e) => e.progress.stage),
        contains(TextIngestStage.converting),
      );
      expect(_filesBelow(_staging), isEmpty);
    });

    test('a refusal comes back from the worker', () async {
      final source = await _pick('drm.epub', epubWithEncryptionXml(adeptXml()));
      _expectRefused(
        await _pipeline(worker: worker(_IsolateConverter.new)).ingest(source),
        TextRefusal.drmProtected,
        TextIngestStage.validating,
      );
    }, tags: 'security');

    test('a converter that never yields is killed on cancel', () async {
      final source = await _pick('Dracula.epub', _sampleEpub);
      final token = ImportCancelToken();
      final task = _pipeline(worker: worker(_StuckConverter.new))
          .start(source, cancelToken: token);
      task.events.listen((e) {
        if (e case TextIngestProgressed(:final progress)
            when progress.stage == TextIngestStage.converting) {
          // The converter is about to spin; let it start first.
          Timer(const Duration(milliseconds: 50), token.cancel);
        }
      });
      final outcome = await task.outcome.timeout(const Duration(seconds: 10));
      expect(
        _is<TextIngestCancelled>(outcome).stage,
        TextIngestStage.converting,
      );
      _expectNothingStored();
    });
  });
}

final class _ConverterWithoutTitle implements TextConverter {
  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    await _writeFile(fileSystem, '${request.cacheDirectory}/0.json', '[]');
    return const TextConverted(chapterCount: 1, convertedVersion: 1);
  }
}

/// Created inside the worker isolate.
final class _IsolateConverter implements TextConverter {
  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    await _writeFile(fileSystem, '${request.cacheDirectory}/0.json', '[]');
    onProgress?.call(1);
    return const TextConverted(
      chapterCount: 1,
      convertedVersion: 1,
      title: 'From the worker',
    );
  }
}

/// Spins without ever yielding, so only killing the isolate stops it.
final class _StuckConverter implements TextConverter {
  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    var n = 0;
    while (n >= 0) {
      n = (n + 1) % 1000;
    }
    return const TextConverted(chapterCount: 1, convertedVersion: 1);
  }
}
