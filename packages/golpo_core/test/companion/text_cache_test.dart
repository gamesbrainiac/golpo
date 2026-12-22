// Tests of the chapter cache's layout fields (add-companion-texts task 2.25):
// round trip of random blocks, clamping of tampered files, and a cache of
// the old layout being rebuilt rather than misread.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

BlockLayout _randomLayout(Random r) => r.nextInt(3) == 0
    ? BlockLayout.none
    : BlockLayout(
        alignment: r.nextBool()
            ? null
            : BlockAlignment.values[r.nextInt(BlockAlignment.values.length)],
        indentSteps: r.nextInt(BlockLayout.maxIndentSteps + 1),
        marginStartSteps: r.nextInt(BlockLayout.maxIndentSteps + 1),
        marginEndSteps: r.nextInt(BlockLayout.maxIndentSteps + 1),
        spacingBeforeSteps: r.nextInt(BlockLayout.maxSpacingSteps + 1),
        spacingAfterSteps: r.nextInt(BlockLayout.maxSpacingSteps + 1),
      );

TextBlock _randomBlock(Random r, int depth) {
  final layout = _randomLayout(r);
  switch (r.nextInt(depth > 1 ? 4 : 6)) {
    case 0:
      return ParagraphBlock([TextRun('p${r.nextInt(99)}')], layout: layout);
    case 1:
      return HeadingBlock(1 + r.nextInt(6), [
        TextRun('h${r.nextInt(99)}'),
      ], layout: layout);
    case 2:
      return PreformattedBlock(' pre ${r.nextInt(99)}', layout: layout);
    case 3:
      return HorizontalRuleBlock(layout: layout);
    case 4:
      return BlockQuoteBlock([
        for (var i = 0; i < 2; i++) _randomBlock(r, depth + 1),
      ], layout: layout);
    default:
      return ListBlock(
        ordered: r.nextBool(),
        items: [
          TextListItem([_randomBlock(r, depth + 1)]),
        ],
        layout: layout,
      );
  }
}

TextChapter _chapter(List<TextBlock> blocks) =>
    TextChapter(id: 'c0', title: 'One', blocks: blocks);

Map<String, Object?> _tampered(Map<String, Object?> block) {
  final json = jsonDecode(
    utf8.decode(
      encodeTextChapter(
        _chapter(const [
          ParagraphBlock([TextRun('x')]),
        ]),
      ),
    ),
  ) as Map<String, Object?>;
  json['blocks'] = [block];
  return json;
}

void main() {
  test('the default layout writes no keys', () {
    final text = utf8.decode(
      encodeTextChapter(
        _chapter(const [
          ParagraphBlock([TextRun('x')]),
        ]),
      ),
    );
    expect(text, isNot(contains('"al"')));
    expect(text, isNot(contains('"in"')));
  });

  test('random blocks round trip with their layout', () {
    final r = Random(225);
    for (var n = 0; n < 200; n++) {
      final chapter = _chapter([
        for (var i = 0; i < 1 + r.nextInt(6); i++) _randomBlock(r, 0),
      ]);
      final bytes = encodeTextChapter(chapter);
      final back = decodeTextChapter(bytes);
      expect(back, chapter);
      expect(encodeTextChapter(back), bytes);
    }
  });

  test('layout takes part in equality and toString', () {
    const a = ParagraphBlock([TextRun('x')]);
    final b = ParagraphBlock([
      const TextRun('x'),
    ], layout: BlockLayout(alignment: BlockAlignment.center));
    expect(a, isNot(b));
    expect(b.layout.toString(), contains('center'));
    expect(b.toString(), contains('center'));
  });

  test('construction clamps', () {
    final l = BlockLayout(
      indentSteps: 99,
      marginStartSteps: -3,
      spacingBeforeSteps: 99,
    );
    expect(l.indentSteps, BlockLayout.maxIndentSteps);
    expect(l.marginStartSteps, 0);
    expect(l.spacingBeforeSteps, BlockLayout.maxSpacingSteps);
  });

  group('a tampered file', () {
    test('out-of-range steps are clamped, not trusted', () {
      final json = _tampered({
        't': 'p',
        's': [
          {'t': 'text', 'x': 'x'},
        ],
        'in': 1000000,
        'ms': -5,
        'me': 9,
        'sb': 77,
        'sa': 5,
        'al': 'c',
      });
      final b = decodeTextChapter(utf8.encode(jsonEncode(json))).blocks.single;
      expect(b.layout.indentSteps, BlockLayout.maxIndentSteps);
      expect(b.layout.marginStartSteps, 0);
      expect(b.layout.marginEndSteps, BlockLayout.maxIndentSteps);
      expect(b.layout.spacingBeforeSteps, BlockLayout.maxSpacingSteps);
      expect(b.layout.spacingAfterSteps, BlockLayout.maxSpacingSteps);
      expect(b.layout.alignment, BlockAlignment.center);
    });

    test('wrong types and unknown alignments are format errors', () {
      for (final bad in [
        {'in': '3'},
        {'sb': 1.5},
        {'al': 'zz'},
        {'al': 3},
      ]) {
        final json = _tampered({'t': 'p', 's': <Object?>[], ...bad});
        expect(
          () => decodeTextChapter(utf8.encode(jsonEncode(json))),
          throwsA(isA<TextCacheFormatException>()),
          reason: '$bad',
        );
      }
    });
  });

  group('an old cache', () {
    late Directory tmp;
    late TextCacheStore store;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('golpo-layout-cache');
      store = TextCacheStore(
        const IoImportFileSystem(),
        '${tmp.path}/chapters',
      );
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('of format 1 is rebuilt once, not misread', () async {
      final doc = TextDocument(
        converterVersion: 3,
        chapters: [
          _chapter(const [
            ParagraphBlock([TextRun('x')]),
          ]),
        ],
      );
      await store.write(doc);
      final manifest = File('${tmp.path}/chapters/manifest.json');
      manifest.writeAsStringSync(
        manifest.readAsStringSync().replaceFirst('"format":2', '"format":1'),
      );
      final r = await store.open(currentVersion: 3);
      expect(r, isA<TextCacheRebuildNeeded>());
      expect(
        (r as TextCacheRebuildNeeded).reason,
        TextCacheRebuildReason.versionMismatch,
      );
      await store.write(doc);
      expect(await store.open(currentVersion: 3), isA<TextCacheReady>());
    });

    test('built by the previous converter versions is rebuilt', () async {
      await store.write(
        TextDocument(
          converterVersion: epubConverterVersion - 1,
          chapters: [
            _chapter(const [
              ParagraphBlock([TextRun('x')]),
            ]),
          ],
        ),
      );
      final r = await store.open(currentVersion: epubConverterVersion);
      expect(r, isA<TextCacheRebuildNeeded>());
    });
  });
}
