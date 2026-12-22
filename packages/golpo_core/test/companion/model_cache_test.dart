// Tests of the internal text model and its per-chapter JSON cache
// (add-companion-texts task 2.2): round trip, stable encoding, strict
// decoding, version mismatch, corrupt files and atomic writes.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

const _version = 3;

TextDocument _sample({int version = _version}) => TextDocument(
  converterVersion: version,
  title: 'A Book',
  language: 'en',
  chapters: [
    const TextChapter(
      id: 'c0',
      title: 'One',
      blocks: [
        HeadingBlock(1, [TextRun('One')], anchorIds: ['top']),
        ParagraphBlock(
          [
            TextRun('Hello '),
            StyledSpan(TextSpanStyle.emphasis, [TextRun('world')]),
            LineBreakSpan(),
            StyledSpan(TextSpanStyle.strong, [
              StyledSpan(TextSpanStyle.superscript, [TextRun('2')]),
            ]),
            LinkSpan(ExternalLinkTarget('https://example.org/'), [
              TextRun('site'),
            ]),
            NoteReferenceSpan(InternalLinkTarget('c1', 'fn1'), [TextRun('1')]),
            LinkSpan(InternalLinkTarget('c1'), [TextRun('next')]),
          ],
          anchorIds: ['p1'],
        ),
        BlockQuoteBlock([
          ParagraphBlock([TextRun('quoted')]),
        ]),
        ListBlock(
          ordered: true,
          start: 3,
          items: [
            TextListItem([
              ParagraphBlock([TextRun('a')]),
            ]),
            TextListItem([
              ParagraphBlock([TextRun('b')]),
              ListBlock(
                ordered: false,
                items: [
                  TextListItem([
                    ParagraphBlock([TextRun('nested')]),
                  ]),
                ],
              ),
            ]),
          ],
        ),
        PreformattedBlock('  code\n  more'),
        HorizontalRuleBlock(),
        TextImageBlock(
          path: 'img/0.png',
          altText: 'A map',
          width: 640,
          height: 480,
        ),
        TableBlock([
          [
            TextTableCell([TextRun('h')], header: true),
            TextTableCell([TextRun('v')]),
          ],
        ]),
      ],
    ),
    const TextChapter(
      id: 'c1',
      title: 'Two',
      blocks: [
        ParagraphBlock([TextRun('Note')], anchorIds: ['fn1']),
      ],
    ),
  ],
);

void main() {
  late Directory tmp;
  late TextCacheStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('golpo-model-cache');
    store = TextCacheStore(const IoImportFileSystem(), '${tmp.path}/chapters');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<TextManifest> openReady() async {
    final r = await store.open(currentVersion: _version);
    return (r as TextCacheReady).manifest;
  }

  group('cache round trip', () {
    test('writes and reads back the same document', () async {
      final doc = _sample();
      await store.write(doc);
      final manifest = await openReady();
      expect(manifest, doc.manifest);
      expect(manifest.chapters.map((c) => c.id), ['c0', 'c1']);
      expect(manifest.indexOfChapter('c1'), 1);
      for (var i = 0; i < doc.chapters.length; i++) {
        final read = await store.readChapter(manifest, i);
        expect((read as TextChapterReady).chapter, doc.chapters[i]);
      }
      expect(
        Directory('${tmp.path}/chapters')
            .listSync()
            .map((e) => e.uri.pathSegments.last),
        unorderedEquals(['manifest.json', '0.json', '1.json']),
      );
    });

    test('encoding is deterministic', () {
      final a = encodeTextChapter(_sample().chapters[0]);
      final b = encodeTextChapter(_sample().chapters[0]);
      expect(a, b);
      expect(
        utf8.decode(encodeTextManifest(_sample().manifest)),
        '{"format":1,"converterVersion":3,"title":"A Book","language":"en",'
        '"chapters":[{"id":"c0","title":"One","blocks":8},'
        '{"id":"c1","title":"Two","blocks":1}]}',
      );
      expect(
        utf8.decode(encodeTextChapter(_sample().chapters[1])),
        '{"id":"c1","title":"Two","blocks":[{"t":"p","s":[{"t":"text",'
        '"x":"Note"}],"a":["fn1"]}]}',
      );
    });

    test('a rewrite replaces files and drops chapters that are gone', () async {
      await store.write(_sample());
      final shorter = TextDocument(
        converterVersion: _version,
        chapters: [_sample().chapters[1]],
      );
      await store.write(shorter);
      final manifest = await openReady();
      expect(manifest.chapters.length, 1);
      expect(File('${tmp.path}/chapters/1.json').existsSync(), isFalse);
    });

    test('leaves no temporary file behind', () async {
      await store.write(_sample());
      final names = Directory('${tmp.path}/chapters')
          .listSync()
          .map((e) => e.uri.pathSegments.last);
      expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
    });
  });

  group('rebuild needed', () {
    test('a different converter version', () async {
      await store.write(_sample(version: 2));
      final r = await store.open(currentVersion: _version);
      expect(r, isA<TextCacheRebuildNeeded>());
      expect(
        (r as TextCacheRebuildNeeded).reason,
        TextCacheRebuildReason.versionMismatch,
      );
    });

    test('no cache at all', () async {
      final r = await store.open(currentVersion: _version);
      expect(
        (r as TextCacheRebuildNeeded).reason,
        TextCacheRebuildReason.missing,
      );
    });

    test('a corrupt chapter file, without an exception', () async {
      await store.write(_sample());
      final manifest = await openReady();
      File('${tmp.path}/chapters/1.json').writeAsStringSync('{"id": nope');
      final r = await store.readChapter(manifest, 1);
      expect(r, isA<TextChapterRebuildNeeded>());
      expect(
        (r as TextChapterRebuildNeeded).reason,
        TextCacheRebuildReason.corrupt,
      );
    });

    test('a missing chapter file', () async {
      await store.write(_sample());
      final manifest = await openReady();
      File('${tmp.path}/chapters/0.json').deleteSync();
      final r = await store.readChapter(manifest, 0);
      expect(
        (r as TextChapterRebuildNeeded).reason,
        TextCacheRebuildReason.missing,
      );
    });

    test('a chapter that disagrees with the manifest', () async {
      await store.write(_sample());
      final manifest = await openReady();
      File('${tmp.path}/chapters/1.json')
          .writeAsBytesSync(encodeTextChapter(_sample().chapters[0]));
      final r = await store.readChapter(manifest, 1);
      expect(r, isA<TextChapterRebuildNeeded>());
    });

    test('a corrupt manifest', () async {
      await store.write(_sample());
      File('${tmp.path}/chapters/manifest.json').writeAsStringSync('[]');
      final r = await store.open(currentVersion: _version);
      expect(
        (r as TextCacheRebuildNeeded).reason,
        TextCacheRebuildReason.corrupt,
      );
    });

    test('invalidate asks for a rebuild', () async {
      await store.write(_sample());
      await store.invalidate();
      expect(
        await store.open(currentVersion: _version),
        isA<TextCacheRebuildNeeded>(),
      );
    });
  });

  group('strict decoding', () {
    TextChapter decode(Object json) =>
        decodeTextChapter(utf8.encode(jsonEncode(json)));

    Map<String, Object?> chapterWith(Object? block) => {
      'id': 'c0',
      'title': 'T',
      'blocks': [block],
    };

    test('rejects an unknown block type', () {
      expect(
        () => decode(chapterWith({'t': 'script', 'x': 'alert(1)'})),
        throwsA(isA<TextCacheFormatException>()),
      );
    });

    test('rejects an unknown span type', () {
      expect(
        () => decode(
          chapterWith({
            't': 'p',
            's': [
              {'t': 'iframe'},
            ],
          }),
        ),
        throwsA(isA<TextCacheFormatException>()),
      );
    });

    test('rejects wrong types', () {
      for (final bad in <Object?>[
        {'t': 'p', 's': 'text'},
        {'t': 'h', 'level': '1', 's': <Object?>[]},
        {'t': 'h', 'level': 7, 's': <Object?>[]},
        {'t': 'pre', 'x': 5},
        {'t': 'p'},
        {
          't': 'p',
          's': <Object?>[],
          'a': ['bad id'],
        },
        {'t': 'img', 'src': '../x.png', 'alt': ''},
        {'t': 'img', 'src': 'img/../x.png', 'alt': ''},
        {'t': 'img', 'src': 'http://x/y.png', 'alt': ''},
        'text',
      ]) {
        expect(
          () => decode(chapterWith(bad)),
          throwsA(isA<TextCacheFormatException>()),
          reason: '$bad',
        );
      }
    });

    test('rejects a duplicate anchor and a bad chapter id', () {
      expect(
        () => decode({
          'id': 'c0',
          'title': 'T',
          'blocks': [
            {
              't': 'hr',
              'a': ['x'],
            },
            {
              't': 'hr',
              'a': ['x'],
            },
          ],
        }),
        throwsA(isA<TextCacheFormatException>()),
      );
      expect(
        () => decode({'id': '../c', 'title': 'T', 'blocks': <Object?>[]}),
        throwsA(isA<TextCacheFormatException>()),
      );
    });

    test('rejects an oversized string, too many blocks and deep nesting', () {
      expect(
        () => decode(
          chapterWith({
            't': 'pre',
            'x': 'a' * (CompanionTextLimits.maxTextStringChars + 1),
          }),
        ),
        throwsA(isA<TextCacheFormatException>()),
      );
      expect(
        () => decode({
          'id': 'c0',
          'title': 'T',
          'blocks': List.filled(CompanionTextLimits.maxBlocksPerChapter + 1, {
            't': 'hr',
          }),
        }),
        throwsA(isA<TextCacheFormatException>()),
      );
      Object nested = {'t': 'hr'};
      for (var i = 0; i < CompanionTextLimits.maxBlockNesting + 2; i++) {
        nested = {
          't': 'quote',
          'b': [nested],
        };
      }
      expect(
        () => decode(chapterWith(nested)),
        throwsA(isA<TextCacheFormatException>()),
      );
    });

    test('rejects non-JSON and non-UTF-8 bytes', () {
      expect(
        () => decodeTextChapter(utf8.encode('not json')),
        throwsA(isA<TextCacheFormatException>()),
      );
      expect(
        () => decodeTextChapter([0xff, 0xfe, 0x00]),
        throwsA(isA<TextCacheFormatException>()),
      );
    });

    test('a manifest with a duplicate chapter id is rejected', () {
      expect(
        () => decodeTextManifest(
          utf8.encode(
            jsonEncode({
              'format': 1,
              'converterVersion': 1,
              'chapters': [
                {'id': 'a', 'title': '', 'blocks': 0},
                {'id': 'a', 'title': '', 'blocks': 0},
              ],
            }),
          ),
        ),
        throwsA(isA<TextCacheFormatException>()),
      );
    });
  });

  group('writing refuses a document that cannot be read back', () {
    test('duplicate chapter ids', () async {
      final c = _sample().chapters[0];
      expect(
        () => store.write(TextDocument(converterVersion: 1, chapters: [c, c])),
        throwsArgumentError,
      );
    });

    test('an unsafe image path', () async {
      expect(
        () => store.write(
          const TextDocument(
            converterVersion: 1,
            chapters: [
              TextChapter(
                id: 'c0',
                title: '',
                blocks: [TextImageBlock(path: '../../etc/passwd')],
              ),
            ],
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('positions', () {
    test('order by chapter, block, offset', () {
      const a = TextLocation(chapterIndex: 1, blockIndex: 5, charOffset: 9);
      const b = TextLocation(chapterIndex: 2);
      const c = TextLocation(chapterIndex: 1, blockIndex: 5, charOffset: 10);
      expect(a < b, isTrue);
      expect(a < c, isTrue);
      expect(b > c, isTrue);
      expect(a.compareTo(a), 0);
      expect([b, c, a, TextLocation.start]..sort(), [
        TextLocation.start,
        a,
        c,
        b,
      ]);
    });

    test('clamp to the manifest and to a chapter', () async {
      final doc = _sample();
      final m = doc.manifest;
      expect(
        const TextLocation(chapterIndex: 9, blockIndex: 3).clampedTo(m),
        const TextLocation(chapterIndex: 1, blockIndex: 0),
      );
      expect(
        const TextLocation(
          chapterIndex: 0,
          blockIndex: 99,
          charOffset: 4,
        ).clampedTo(m),
        const TextLocation(chapterIndex: 0, blockIndex: 7),
      );
      const inside = TextLocation(
        chapterIndex: 0,
        blockIndex: 1,
        charOffset: 4,
      );
      expect(inside.clampedTo(m), inside);
      expect(
        const TextLocation(
          chapterIndex: 0,
          blockIndex: 0,
          charOffset: 50,
        ).clampedInChapter(doc.chapters[0]),
        const TextLocation(chapterIndex: 0, charOffset: 3),
      );
      expect(
        const TextLocation(chapterIndex: 3)
            .clampedTo(const TextManifest(converterVersion: 1, chapters: [])),
        TextLocation.start,
      );
    });

    test('plain text counts line breaks and nested blocks', () {
      final p = _sample().chapters[0].blocks[1];
      expect(p.plainText, 'Hello world\n2site1next');
      expect(_sample().chapters[0].blockOfAnchor('p1'), 1);
      expect(_sample().chapters[0].blockOfAnchor('missing'), isNull);
    });
  });
}
