// A plain text with thousands of chapter headings is prepared in proportion
// to its size (add-companion-texts task 2.32). Before, the chapter cache wrote
// one file at a time, each flushed, and the commit moved them one at a time:
// 5,000 chapters took 2.7 to 10.7 s on a loaded Mac (see the task report).
@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/src/companion/model/bounded_parallel.dart';
import 'package:test/test.dart';

import '../support/import_test_file_systems.dart';

const _p1 =
    'The lamp was lit on night and the harbour was quiet. Nobody came by the '
    'road, and the keeper wrote down the weather.';
const _p2 =
    'On the next morning the boats went out again, as they always had, and '
    'the tide took the last of the fog.';

String _book(int headings) {
  final b = StringBuffer('A Long Book\n\n');
  for (var i = 1; i <= headings; i++) {
    b.write('Chapter $i\n\n$_p1\n\n$_p2\n\n');
  }
  return b.toString();
}

late Directory _tmp;
late String _root;
late HookedFileSystem _fs;

String get _staging => '$_root/${TextIngestLayout.stagingDirectory}';
String get _texts => '$_root/${TextIngestLayout.textsDirectory}';

TextIngestPipeline _pipeline() => TextIngestPipeline(
  fileSystem: _fs,
  storageRoot: FixedStorageRoot(_root),
  worker: InProcessTextIngestWorker(
    fileSystem: _fs,
    inflater: createIoZipInflater,
    converter: const TextConverterRegistry.production(),
  ),
);

Future<TextFileSource> _pick(String text) async {
  final path = '${_tmp.path}/picked/book.txt';
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  return (await TextFileSource.stat(_fs, path))!;
}

int _filesBelow(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return 0;
  return d.listSync(recursive: true).whereType<File>().length;
}

void _expectNothingStored() {
  expect(_filesBelow(_staging), 0, reason: 'staging is not empty');
  expect(_filesBelow(_texts), 0, reason: 'a text was committed');
  final texts = Directory(_texts);
  if (texts.existsSync()) expect(texts.listSync(), isEmpty);
}

void main() {
  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('txt329');
    _root = '${_tmp.path}/storage';
    Directory(_root).createSync();
    _fs = HookedFileSystem(const IoImportFileSystem());
  });
  tearDown(() => _tmp.deleteSync(recursive: true));

  test('6,000 headings: the text is cut at the limit, prepared in proportion '
      'and not flushed once per chapter', () async {
    // The reference run: 500 headings, same machine, same moment.
    final small = Stopwatch()..start();
    final smallOutcome = await _pipeline().ingest(await _pick(_book(500)));
    small.stop();
    expect(smallOutcome, isA<TextIngestSucceeded>());
    _fs.flushCount = 0;

    final big = Stopwatch()..start();
    final outcome = await _pipeline().ingest(await _pick(_book(6000)));
    big.stop();
    final text = (outcome as TextIngestSucceeded).text;

    // The limit is not loosened: 5,000 chapters, no more.
    expect(text.chapterCount, CompanionTextLimits.maxTextChapters);
    // One flush for the original, one for the manifest: not 5,000.
    expect(_fs.flushCount, lessThanOrEqualTo(10));
    // 6,000 headings take at most 20 s whatever the machine, and at most
    // 40 times the 500 run (linear is 10 times; the load of a busy
    // machine shows in both runs).
    expect(big.elapsed, lessThan(const Duration(seconds: 20)));
    expect(
      big.elapsedMilliseconds,
      lessThan(40 * (small.elapsedMilliseconds + 50)),
      reason:
          '500: ${small.elapsedMilliseconds} ms, '
          '6,000: ${big.elapsedMilliseconds} ms',
    );

    // Every chapter file is in place and the cache opens and reads.
    final cache = '$_texts/${text.textId}/chapters';
    final store = TextCacheStore(_fs, cache);
    final open = await store.open(currentVersion: text.convertedVersion);
    final manifest = (open as TextCacheReady).manifest;
    expect(manifest.chapters, hasLength(5000));
    for (final i in [0, 2499, 4999]) {
      expect(await store.readChapter(manifest, i), isA<TextChapterReady>());
    }
    expect(
      Directory(cache)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tmp')),
      isEmpty,
    );
    expect(_filesBelow(_staging), 0);
  });

  test(
    'a failure in the middle of the chapter writes leaves nothing',
    () async {
      var created = 0;
      _fs.beforeCreateWrite = (path) {
        if (path.contains('/chapters/') && ++created == 2500) {
          throw const ImportIoException(ImportIoErrorKind.other, 'EIO');
        }
      };
      final outcome = await _pipeline().ingest(await _pick(_book(6000)));
      expect(outcome, isNot(isA<TextIngestSucceeded>()));
      expect(created, greaterThanOrEqualTo(2500));
      _expectNothingStored();
    },
  );

  test('a kill in the middle of the chapter writes leaves nothing after the '
      'start-up cleanup', () async {
    var created = 0;
    final stuck = Completer<void>();
    final reached = Completer<void>();
    _fs.beforeCreateWrite = (path) async {
      if (path.contains('/chapters/') && ++created >= 2500) {
        // Every writer stops here, as in a process that is gone.
        if (!reached.isCompleted) reached.complete();
        await stuck.future;
      }
    };
    final running = _pipeline().ingest(await _pick(_book(6000)));
    await reached.future;
    // Writes already past the hook finish; then nothing moves any more.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // The app is "killed" here: some chapter files are in staging, no text
    // directory and no row exist. The next start's cleanup finds only that.
    expect(_filesBelow(_staging), greaterThan(100));
    expect(Directory(_texts).existsSync() ? _filesBelow(_texts) : 0, 0);
    final report = await _pipeline().cleanUpStale(isCommitted: (_) => false);
    expect(report.removedStaging, hasLength(1));
    expect(report.removedTextDirectories, isEmpty);
    _expectNothingStored();

    // Let the "dead" ingest end so the test directory can go.
    stuck.completeError(
      const ImportIoException(ImportIoErrorKind.other, 'killed'),
    );
    await running;
  });

  group('forEachBounded', () {
    test(
      'never runs more than the limit at once and runs every item',
      () async {
        var running = 0;
        var peak = 0;
        final seen = <int>[];
        await forEachBounded(List.generate(50, (i) => i), 4, (i) async {
          peak = peak < ++running ? running : peak;
          await Future<void>.delayed(const Duration(milliseconds: 1));
          seen.add(i);
          running--;
        });
        expect(peak, 4);
        expect(seen..sort(), List.generate(50, (i) => i));
      },
    );

    test('after a failure starts nothing new, waits for the running ones and '
        'rethrows the first error', () async {
      var running = 0;
      var started = 0;
      await expectLater(
        forEachBounded(List.generate(100, (i) => i), 4, (i) async {
          started++;
          running++;
          await Future<void>.delayed(const Duration(milliseconds: 2));
          running--;
          if (i == 10) throw StateError('first');
        }),
        throwsA(isA<StateError>()),
      );
      expect(running, 0, reason: 'a write was still running after the throw');
      expect(started, lessThan(100));
    });
  });
}
