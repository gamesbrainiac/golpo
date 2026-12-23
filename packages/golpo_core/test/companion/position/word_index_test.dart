// Tests of the word-offset index (add-companion-texts task 3.16): the
// counting rules, the fixture book's numbers, matter exclusion, block
// alignment, build at link, rebuild with the cache, hostile files, atomic
// writes, the size of a 100,000-word chapter and clean-up on delete.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/companion_link_world.dart';
import '../../support/estimate_book_fixture.dart';
import '../../support/import_test_file_systems.dart';
import '../../support/word_index_support.dart';

const _fs = IoImportFileSystem();

void main() {
  group('counting words', () {
    const table = <String, int>{
      '': 0,
      '   \n\t ': 0,
      'one': 1,
      'one two  three\nfour': 4,
      "don't stop": 2,
      'don’t stop': 2,
      "rock 'n' roll": 3,
      'e.g. this': 2,
      'Mr. Smith': 2,
      'end.Next': 1,
      '3.14 and 1,000': 3,
      '1,000,000': 1,
      'well-known': 2,
      'mother-in-law': 3,
      'up—down': 2,
      '— – -- ...': 0,
      'snake_case': 2,
      'chapter12 x7': 2,
      'Zoë café naïve': 3,
      'Ελληνικά λέξεις': 2,
      'Привет мир': 2,
      '안녕하세요 세계': 2,
      '今日は晴れです': 7,
      'カタカナ': 4,
      'ひらがな。漢字！': 6,
      'สวัสดีครับ': 4,
      'hello 世界 world': 4,
      '😀 🎉': 0,
      '(quoted) “words,” here!': 3,
      'a1 b2 3c': 3,
      'x\u0301y': 1,
    };
    table.forEach((text, expected) {
      test(jsonEncode(text), () => expect(countWords(text), expected));
    });

    test('a million characters count in linear time', () {
      final big = List.filled(200000, 'word').join(' ');
      final watch = Stopwatch()..start();
      expect(countWords(big), 200000);
      expect(watch.elapsedMilliseconds, lessThan(budgetOf(3000)));
    });
  });

  group('the fixture book', () {
    final manifest = loadEstimateBookManifest();
    final chapters = (manifest['text']! as List<Object?>)
        .cast<Map<String, Object?>>();

    test('counted words and block offsets match the manifest', () {
      final excluded = <String, Set<int>>{};
      final docChapters = <TextChapter>[];
      for (final c in chapters) {
        final blocks = estimateBookBlocks(c);
        final id = 'c${c['index']}';
        excluded[id] = {
          for (var i = 0; i < blocks.length; i++)
            if (blocks[i].kind != 'story') i,
        };
        docChapters.add(
          TextChapter(
            id: id,
            title: c['title']! as String,
            blocks: [for (final b in blocks) paragraph(b.text)],
          ),
        );
      }
      final index = buildWordIndex(
        TextDocument(converterVersion: 1, chapters: docChapters),
        detector: (chapter) => excluded[chapter.id]!,
      );
      for (final c in chapters) {
        final ci = index.chapterById('c${c['index']}')!;
        expect(ci.totalWords, c['countedWords'], reason: '${c['title']}');
        expect(ci.blockCount, estimateBookBlocks(c).length);
      }
      for (final p
          in (manifest['probes']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        final word = p['expectedWord'] as int?;
        if (word == null) continue;
        final a = (manifest['audio']! as List<Object?>)
            .cast<Map<String, Object?>>()
            .firstWhere((a) => a['index'] == p['audioChapter']);
        final ci = index.chapterById('c${a['text']}')!;
        expect(
          ci.blockOfWord(word),
          p['expectedBlock'],
          reason: '${p['name']}',
        );
      }
      expect(index.chapterById('c5')!.matter, MatterPlacement.back);
      expect(index.bodyWords, 3700 + 4000 + 53 + 100000);
    });
  });

  group('which blocks count', () {
    test(
      'a licence heading starts an excluded run; deeper headings stay in it',
      () {
        final c = TextChapter(
          id: 'a',
          title: 'Chapter 1',
          blocks: [
            const HeadingBlock(1, [TextRun('Chapter 1')]),
            paragraph('one two'),
            const HeadingBlock(2, [
              TextRun('The Full Project Gutenberg License'),
            ]),
            paragraph('legal words here'),
            const HeadingBlock(3, [TextRun('Section 1')]),
            paragraph('more legal'),
            const HeadingBlock(2, [TextRun('A New Scene')]),
            paragraph('three four five'),
          ],
        );
        expect(detectMatterBlocks(c), {2, 3, 4, 5});
        final i = buildWordIndex(
          TextDocument(converterVersion: 1, chapters: [c]),
        ).chapters.single;
        expect(i.totalWords, 10);
        expect(i.blockOfWord(3), 1);
        expect(i.blockOfWord(5), 6);
      },
    );

    test('the chapter\'s own heading is never matter', () {
      final c = TextChapter(
        id: 'a',
        title: 'Foreword',
        blocks: [
          const HeadingBlock(1, [TextRun('Foreword')]),
          paragraph('kind words from a friend'),
        ],
      );
      expect(detectMatterBlocks(c), isEmpty);
      final i = buildWordIndex(TextDocument(converterVersion: 1, chapters: [c]))
          .chapters
          .single;
      expect(i.matter, MatterPlacement.front);
      expect(i.totalWords, 6);
    });

    test('Project Gutenberg boilerplate paragraphs are not counted', () {
      final c = TextChapter(
        id: 'a',
        title: 'Chapter 1',
        blocks: [
          paragraph('Produced by Some Volunteers'),
          paragraph('the story begins here'),
          paragraph('*** END OF THE PROJECT GUTENBERG EBOOK ***'),
          // Long paragraphs that start alike are story.
          paragraph('Produced by ${words('w', 200)}'),
        ],
      );
      expect(detectMatterBlocks(c), {0, 2});
    });

    test('images and rules count zero but keep their block index', () {
      final i = buildWordIndex(sampleWordDocument()).chapterById('c1')!;
      expect(i.totalWords, 25);
      expect(List.of(i.blockStarts), [0, 10, 10, 10]);
      expect(i.blockOfWord(10), 0);
      expect(i.blockOfWord(11), 3);
      expect(i.blockOfWord(0), isNull);
      expect(i.blockOfWord(26), isNull);
    });

    test('the sample document', () {
      final index = buildWordIndex(sampleWordDocument());
      expect(index.chapters.map((c) => c.totalWords), [102, 25, 10]);
      expect(List.of(index.chapters[0].blockStarts), [0, 2, 62, 102, 102]);
      expect(index.chapters[0].matter, MatterPlacement.body);
      expect(index.chapters[2].matter, MatterPlacement.back);
      expect(index.bodyWords, 127);
    });

    test(
      'block indexes follow the normaliser when it splits a block',
      () async {
        final dir = Directory.systemTemp.createTempSync('golpo_wi_split_');
        addTearDown(() => dir.deleteSync(recursive: true));
        // 30,000 characters: over the per-block limit, so the cache splits it.
        final big = paragraph(List.filled(6000, 'word').join(' '));
        final doc = TextDocument(
          converterVersion: 1,
          chapters: [
            TextChapter(id: 'c0', title: 'One', blocks: [big]),
          ],
        );
        final cache = TextCacheStore(_fs, dir.path);
        await cache.write(doc);
        final manifest =
            ((await cache.open(currentVersion: 1)) as TextCacheReady).manifest;
        expect(manifest.chapters.single.blockCount, greaterThan(1));
        final index = await WordIndexStore(
          _fs,
          dir.path,
        ).build(currentVersion: 1);
        final c = index!.chapters.single;
        expect(c.blockCount, manifest.chapters.single.blockCount);
        expect(c.totalWords, 6000);
      },
    );
  });

  group('the file', () {
    late Directory dir;
    late WordIndexStore store;
    late TextDocument doc;
    late String file;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('golpo_wi_');
      doc = sampleWordDocument();
      await TextCacheStore(_fs, dir.path).write(doc);
      store = WordIndexStore(_fs, dir.path);
      file = '${dir.path}/words.json';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'build writes a compact versioned file that loads back equal',
      () async {
        final built = await store.build(currentVersion: 1);
        expect(built, buildWordIndex(doc));
        final text = File(file).readAsStringSync();
        expect(
          text,
          '{"v":1,"cv":1,"c":[["c0",102,0,[0,2,62,102,102]],'
          '["c1",25,0,[0,10,10,10]],["c2",10,2,[0]]]}',
        );
        expect(await store.load(currentVersion: 1), built);
        expect(File('$file.tmp').existsSync(), isFalse);
      },
    );

    test('load never builds; loadOrBuild builds a missing file', () async {
      expect(await store.load(currentVersion: 1), isNull);
      expect(File(file).existsSync(), isFalse);
      final index = await store.loadOrBuild(currentVersion: 1);
      expect(index, isNotNull);
      expect(File(file).existsSync(), isTrue);
    });

    test('a cache of another converter version gives nothing', () async {
      await store.build(currentVersion: 1);
      expect(await store.load(currentVersion: 2), isNull);
      expect(await store.build(currentVersion: 2), isNull);
    });

    test('a file built from an older cache is not trusted', () async {
      await store.build(currentVersion: 1);
      // Same chapters, new converter version, as after a converter bump.
      await TextCacheStore(_fs, dir.path).write(sampleWordDocument(version: 2));
      expect(await store.load(currentVersion: 2), isNull);
      final rebuilt = await store.loadOrBuild(currentVersion: 2);
      expect(rebuilt!.converterVersion, 2);
      expect(await store.load(currentVersion: 2), rebuilt);
    });

    test('a changed chapter list is not trusted', () async {
      await store.build(currentVersion: 1);
      final other = TextDocument(
        converterVersion: 1,
        chapters: [
          for (final c in doc.chapters.reversed)
            TextChapter(id: c.id, title: c.title, blocks: c.blocks),
        ],
      );
      await TextCacheStore(_fs, dir.path).write(other);
      expect(await store.load(currentVersion: 1), isNull);
    });

    const good =
        '{"v":1,"cv":1,"c":[["c0",102,0,[0,2,62,102,102]],'
        '["c1",25,0,[0,10,10,10]],["c2",10,2,[0]]]}';
    String variant(String from, String to) {
      expect(good, contains(from));
      return good.replaceFirst(from, to);
    }

    final hostile = <String, List<int> Function()>{
      'empty': () => const [],
      'garbage bytes': () => List.generate(300, (i) => (i * 37) & 0xff),
      'truncated': () => utf8.encode(good.substring(0, good.length - 7)),
      'invalid UTF-8': () => [0x7b, 0xff, 0xfe, 0x7d],
      'not an object': () => utf8.encode('[1,2,3]'),
      'null': () => utf8.encode('null'),
      'another format version': () => utf8.encode(variant('"v":1', '"v":2')),
      'version as string': () => utf8.encode(variant('"v":1', '"v":"1"')),
      'version as double': () => utf8.encode(variant('"v":1', '"v":1.0')),
      'other converter version': () => utf8.encode(variant('"cv":1', '"cv":9')),
      'missing chapters': () => utf8.encode('{"v":1,"cv":1}'),
      'a chapter missing': () => utf8.encode(variant(',["c2",10,2,[0]]', '')),
      'a chapter id swapped': () => utf8.encode(variant('"c1"', '"c9"')),
      'a block missing': () =>
          utf8.encode(variant('[0,10,10,10]', '[0,10,10]')),
      'an extra block': () =>
          utf8.encode(variant('[0,10,10,10]', '[0,10,10,10,10]')),
      'offsets going back': () =>
          utf8.encode(variant('[0,2,62,102,102]', '[0,2,62,50,102]')),
      'offset past the total': () =>
          utf8.encode(variant('[0,2,62,102,102]', '[0,2,62,102,103]')),
      'first offset not zero': () =>
          utf8.encode(variant('[0,2,62,102,102]', '[1,2,62,102,102]')),
      'negative total': () => utf8.encode(variant('"c1",25', '"c1",-25')),
      'fractional offset': () =>
          utf8.encode(variant('[0,10,10,10]', '[0,10.5,10,10]')),
      'string offset': () =>
          utf8.encode(variant('[0,10,10,10]', '[0,"10",10,10]')),
      'huge number': () =>
          utf8.encode(variant('"c1",25', '"c1",99999999999999999999')),
      'unknown matter code': () =>
          utf8.encode(variant('"c2",10,2', '"c2",10,7')),
      'chapter entry too short': () =>
          utf8.encode(variant('["c2",10,2,[0]]', '["c2",10]')),
      'words but no blocks': () => utf8.encode(
        '{"v":1,"cv":1,"c":[["c0",102,0,[0,2,62,102,102]],'
        '["c1",25,0,[0,10,10,10]],["c2",10,2,[]]]}',
      ),
      'deep nesting': () => utf8.encode('${'[' * 200000}${']' * 200000}'),
      'oversized': () => utf8.encode(
        '${good.substring(0, good.length - 2)}'
        '${' ' * (CompanionTextLimits.maxWordIndexFileBytes + 1)}]}',
      ),
    };
    hostile.forEach((name, bytes) {
      test('$name is treated as absent and rebuilt', () async {
        File(file).writeAsBytesSync(bytes());
        expect(await store.load(currentVersion: 1), isNull);
        final rebuilt = await store.loadOrBuild(currentVersion: 1);
        expect(rebuilt, buildWordIndex(doc));
        expect(File(file).readAsStringSync(), good);
      });
    });

    test('a directory in the place of the file is absent', () async {
      Directory(file).createSync();
      expect(await store.load(currentVersion: 1), isNull);
      // The build still answers, though it cannot persist.
      expect(await store.loadOrBuild(currentVersion: 1), isNotNull);
    });

    test('a damaged chapter gives no index and no file', () async {
      File('${dir.path}/1.json').writeAsStringSync('nonsense');
      expect(await store.build(currentVersion: 1), isNull);
      expect(File(file).existsSync(), isFalse);
    });

    test(
      'a crash between the temp file and the rename keeps the old file',
      () async {
        await store.build(currentVersion: 1);
        final before = File(file).readAsBytesSync();
        // A different cache so the next build would write other bytes.
        await TextCacheStore(_fs, dir.path).write(
          TextDocument(
            converterVersion: 1,
            chapters: [
              TextChapter(id: 'c0', title: 'x', blocks: [paragraph('a b')]),
            ],
          ),
        );
        final hooked = HookedFileSystem(
          _fs,
          beforeRename: (from, to) {
            if (to.endsWith('words.json')) throw StateError('power cut');
          },
        );
        final crashing = WordIndexStore(hooked, dir.path);
        // The in-memory index is still returned; the file is not replaced.
        expect(await crashing.build(currentVersion: 1), isNotNull);
        expect(File(file).readAsBytesSync(), before);
      },
    );

    test('a failed rename with an I/O error leaves the old file too', () async {
      await store.build(currentVersion: 1);
      final before = File(file).readAsBytesSync();
      final hooked = HookedFileSystem(
        _fs,
        beforeRename: (from, to) {
          throw const ImportIoException(
            ImportIoErrorKind.permissionDenied,
            'no',
          );
        },
      );
      await WordIndexStore(hooked, dir.path).build(currentVersion: 1);
      expect(File(file).readAsBytesSync(), before);
      expect(File('$file.tmp').existsSync(), isFalse);
    });

    test('a failed write leaves no temp file and no index file', () async {
      final hooked = HookedFileSystem(
        _fs,
        beforeWrite: (path, written, length) {
          if (path.endsWith('words.json.tmp')) throw StateError('disk');
        },
      );
      await WordIndexStore(hooked, dir.path).build(currentVersion: 1);
      expect(File(file).existsSync(), isFalse);
      expect(File('$file.tmp').existsSync(), isFalse);
    });

    test('chapters are read one at a time, each once', () async {
      final hooked = HookedFileSystem(_fs);
      await WordIndexStore(hooked, dir.path).build(currentVersion: 1);
      expect(hooked.opened.map((p) => p.split('/').last), [
        'manifest.json',
        '0.json',
        '1.json',
        '2.json',
      ]);
    });

    test('remove deletes the file', () async {
      await store.build(currentVersion: 1);
      await store.remove();
      expect(File(file).existsSync(), isFalse);
    });
  });

  group('a 100,000-word chapter', () {
    test(
      'indexes within a small file, quickly, and answers by binary search',
      () async {
        final dir = Directory.systemTemp.createTempSync('golpo_wi_big_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final doc = TextDocument(
          converterVersion: 1,
          chapters: [
            TextChapter(
              id: 'c0',
              title: 'Chapter 4',
              blocks: [
                for (var i = 0; i < 1000; i++) paragraph(words('gale', 100)),
              ],
            ),
          ],
        );
        await TextCacheStore(_fs, dir.path).write(doc);
        final store = WordIndexStore(_fs, dir.path);
        final watch = Stopwatch()..start();
        final index = (await store.build(currentVersion: 1))!;
        final build = watch.elapsedMilliseconds;
        final size = File('${dir.path}/words.json').lengthSync();
        watch
          ..reset()
          ..start();
        final loaded = (await store.load(currentVersion: 1))!;
        final load = watch.elapsedMilliseconds;
        final c = loaded.chapters.single;
        expect(c.totalWords, 100000);
        expect(c.blockOfWord(33334), 333);
        expect(c.blockOfWord(100000), 999);
        watch
          ..reset()
          ..start();
        for (var w = 1; w <= 100000; w++) {
          c.blockOfWord(w);
        }
        final lookups = watch.elapsedMicroseconds;
        stdout.writeln(
          '100k-word chapter: build $build ms, load $load ms, '
          'file $size bytes, 100000 lookups $lookups us',
        );
        expect(index, loaded);
        expect(size, lessThan(10000));
        expect(build, lessThan(budgetOf(5000)));
        expect(load, lessThan(budgetOf(500)));
        // One lookup is far below the spec's 1 ms: allow 100x the average.
        expect(lookups / 100000, lessThan(budgetOf(100)));
      },
    );

    test('a book over the block budget gets no index', () {
      final builder = WordIndexBuilder(chapterCount: 20);
      final chapter = TextChapter(
        id: 'x',
        title: 'x',
        blocks: List.filled(100000, const HorizontalRuleBlock()),
      );
      expect(() {
        for (var i = 0; i < 11; i++) {
          builder.addChapter(chapter);
        }
      }, throwsA(isA<WordIndexLimitException>()));
    });
  });

  group('through the link service', () {
    late CompanionLinkWorld w;
    late CachingTextConverter converter;
    final epub = currentConverterVersion(TextFormat.epub);

    setUp(() {
      converter = CachingTextConverter(sampleWordDocument(), version: epub);
      w = CompanionLinkWorld.create(realConverter: converter);
    });
    tearDown(() => w.dispose());

    Future<CompanionLinked> link(
      CompanionTextService service,
      String book,
    ) async {
      final source = await w.pick('b.epub', w.fixture('sample-book.epub'));
      final outcome = await service
          .link(source, bookId: book, replace: true)
          .outcome;
      expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
      return outcome as CompanionLinked;
    }

    String wordsFile(String textId) =>
        '${w.textsDirectory}/$textId/chapters/words.json';

    test('the index exists when the matching hook runs, and open parses '
        'nothing', () async {
      final book = await w.addBook('Dracula');
      var existedAtHook = false;
      final service = w.newService(
        onLinked: (bookId, text, restored) {
          existedAtHook = File(wordsFile(text.id)).existsSync();
        },
      );
      final linked = await link(service, book);
      expect(existedAtHook, isTrue);
      expect(File(wordsFile(linked.link.id)).existsSync(), isTrue);

      final runs = converter.runs;
      final opened = (await w.newOpener().open(
        linked.link.id,
      ) as CompanionTextOpened).text;
      expect(opened.rebuilt, isFalse);
      final index = (await opened.wordIndex())!;
      expect(index, buildWordIndex(sampleWordDocument(version: epub)));
      expect(converter.runs, runs, reason: 'no conversion on open');
    });

    test(
      'a failing build does not fail the link; open builds it lazily',
      () async {
        final book = await w.addBook('Dracula');
        final linked = await link(w.service, book);
        File(wordsFile(linked.link.id)).deleteSync();
        final opened = (await w.newOpener().open(
          linked.link.id,
        ) as CompanionTextOpened).text;
        expect(await opened.wordIndex(), isNotNull);
        expect(File(wordsFile(linked.link.id)).existsSync(), isTrue);

        // A link whose cache is not a real one (the fake converter) links fine
        // and has no index.
        w.switchable.real = null;
        final book2 = await w.addBook('Dune');
        final fake = await link(w.service, book2);
        expect(fake.matchHookFailed, isFalse);
        expect(File(wordsFile(fake.link.id)).existsSync(), isFalse);
      },
    );

    test('rebuilt with the cache after cache loss, same estimates', () async {
      final book = await w.addBook('Dracula');
      final linked = await link(w.service, book);
      final opener = w.newOpener();
      final before = blockOfEveryWord(
        (await (await opener.open(linked.link.id) as CompanionTextOpened).text
            .wordIndex())!,
      );
      Directory('${w.textsDirectory}/${linked.link.id}/chapters')
          .deleteSync(recursive: true);

      final reopened =
          (await opener.open(linked.link.id) as CompanionTextOpened).text;
      expect(reopened.rebuilt, isTrue);
      expect(File(wordsFile(linked.link.id)).existsSync(), isTrue);
      final after = blockOfEveryWord((await reopened.wordIndex())!);
      expect(after, before);
      expect(before, isNotEmpty);
    });

    test('rebuilt when a converter version bump rebuilds the cache', () async {
      converter.version = epub - 1;
      final book = await w.addBook('Dracula');
      final linked = await link(w.service, book);
      final store = WordIndexStore(
        _fs,
        '${w.textsDirectory}/${linked.link.id}/chapters',
      );
      expect(
        (await store.load(currentVersion: epub - 1))!.converterVersion,
        epub - 1,
      );
      expect(await store.load(currentVersion: epub), isNull);

      converter.version = epub;
      final reopened = (await w.newOpener().open(
        linked.link.id,
      ) as CompanionTextOpened).text;
      expect(reopened.rebuilt, isTrue);
      final index = (await reopened.wordIndex())!;
      expect(index.converterVersion, epub);
      expect(await store.load(currentVersion: epub), index);
    });

    test('a corrupt words.json is rebuilt on the next open', () async {
      final book = await w.addBook('Dracula');
      final linked = await link(w.service, book);
      File(wordsFile(linked.link.id)).writeAsStringSync('{"v":1');
      final opened = (await w.newOpener().open(
        linked.link.id,
      ) as CompanionTextOpened).text;
      expect(await opened.wordIndex(), isNotNull);
      expect(
        File(wordsFile(linked.link.id)).readAsStringSync(),
        startsWith('{"v":1,"cv":$epub,"c":[['),
      );
    });

    test('unlink with delete and deleting a replaced text remove it', () async {
      final book = await w.addBook('Dracula');
      final first = await link(w.service, book);
      final second = await link(w.service, book);
      expect(File(wordsFile(second.link.id)).existsSync(), isTrue);
      // Replace keeps the old text as an unlinked text, with its index.
      expect(File(wordsFile(first.link.id)).existsSync(), isTrue);
      expect(await w.service.deleteUnlinkedText(first.link.id), isTrue);
      expect(
        Directory('${w.textsDirectory}/${first.link.id}').existsSync(),
        isFalse,
      );

      await w.service.unlink(book, choice: UnlinkChoice.deleteFile);
      expect(
        Directory('${w.textsDirectory}/${second.link.id}').existsSync(),
        isFalse,
      );
      expect(w.textDirectories(), isEmpty);
    });

    test('unlink with keep leaves the index for a later relink', () async {
      final book = await w.addBook('Dracula');
      final linked = await link(w.service, book);
      await w.service.unlink(book, choice: UnlinkChoice.keepFile);
      expect(File(wordsFile(linked.link.id)).existsSync(), isTrue);
    });
  });
}
