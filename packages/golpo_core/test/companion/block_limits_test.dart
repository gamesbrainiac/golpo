// Per-block limits (add-companion-texts task 2.27; security findings
// TXT-220-1 and TXT-220-2): the block normaliser every converter's output
// passes through before the cache splits an over-limit block into blocks of
// the same kind and layout without losing a character, keeps anchors and
// links working, leaves every real book alone, and the cache read refuses a
// chapter written without it.
@Timeout(Duration(seconds: 60))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/epub_convert_support.dart';
import '../support/mobi_fixtures.dart';
import '../support/text_reader_fixtures.dart';

const _maxSpans = CompanionTextLimits.maxSpansPerBlock;
const _maxLinks = CompanionTextLimits.maxLinksPerBlock;
const _maxChars = CompanionTextLimits.maxCharsPerBlock;
const _maxRun = CompanionTextLimits.maxUnbrokenRunChars;

TextChapter _chapter(List<TextBlock> blocks) =>
    TextChapter(id: 'c1', title: 'Chapter One', blocks: blocks);

/// Every piece within the limits, of [kind], with [layout], anchors only on
/// the first, and the text of [original] when concatenated.
void _expectPieces(
  List<TextBlock> pieces,
  TextBlock original, {
  String join = '',
}) {
  expect(pieces.length, greaterThan(1), reason: 'expected a split');
  expect(pieces.map((p) => p.plainText).join(join), original.plainText);
  for (final (i, p) in pieces.indexed) {
    expect(p.runtimeType, original.runtimeType);
    expect(p.layout, original.layout);
    expect(blockCost(p).withinLimits, isTrue, reason: '${blockCost(p)}');
    expect(p.anchorIds, i == 0 ? original.anchorIds : isEmpty);
    expect(normaliseBlock(p).single, same(p), reason: 'idempotent');
  }
}

List<TextSpanNode> _spansOf(TextBlock b) => switch (b) {
  ParagraphBlock(:final spans) || HeadingBlock(:final spans) => spans,
  _ => const [],
};

/// The link target of every character of [blocks], in order (null for a
/// character outside a link): equal before and after a split means every
/// link still covers exactly its text.
List<Object?> _targetsPerChar(List<TextBlock> blocks) {
  final out = <Object?>[];
  void walk(List<TextSpanNode> spans, Object? target) {
    for (final s in spans) {
      switch (s) {
        case TextRun(:final text):
          out.addAll(List.filled(text.length, target));
        case LineBreakSpan():
          out.add(target);
        case StyledSpan(:final children):
          walk(children, target);
        case LinkSpan(target: final t, :final children):
          walk(children, t);
        case NoteReferenceSpan(target: final t, :final children):
          walk(children, t);
      }
    }
  }

  for (final b in blocks) {
    walk(_spansOf(b), null);
  }
  return out;
}

/// The style stack of every character, as a string per character.
List<String> _stylesPerChar(List<TextBlock> blocks) {
  final out = <String>[];
  void walk(List<TextSpanNode> spans, String styles) {
    for (final s in spans) {
      switch (s) {
        case TextRun(:final text):
          out.addAll(List.filled(text.length, styles));
        case LineBreakSpan():
          out.add(styles);
        case StyledSpan(:final style, :final children):
          walk(children, '$styles${style.code} ');
        case LinkSpan(:final children) || NoteReferenceSpan(:final children):
          walk(children, styles);
      }
    }
  }

  for (final b in blocks) {
    walk(_spansOf(b), '');
  }
  // Nested equal styles mean the same as one.
  return [for (final s in out) (s.split(' ').toSet()..remove('')).join(' ')];
}

int _words(String s) =>
    s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

const _prose =
    'The keeper climbed the long stair, trimmed the wick and lit the lamp '
    'again. "Is the ship in?" she asked. ';

String _proseOf(int chars) {
  final b = StringBuffer();
  while (b.length < chars) {
    b.write(_prose);
  }
  return b.toString().substring(0, chars);
}

void main() {
  group('the limits', () {
    test('are named, positive and leave room for every real paragraph', () {
      expect(_maxSpans, greaterThan(CompanionTextLimits.maxSpanNesting));
      expect(_maxLinks, lessThanOrEqualTo(_maxSpans));
      expect(_maxRun, lessThan(_maxChars));
      // TXT already splits paragraphs at its own, smaller, limit.
      expect(
        _maxChars,
        greaterThanOrEqualTo(CompanionTextLimits.txtMaxParagraphChars),
      );
    });

    test('the converter versions were bumped once so caches rebuild', () {
      expect(epubConverterVersion, 5);
      expect(mobiConverterVersion, 5);
      expect(txtConverterVersion, 2);
    });
  });

  group('a block within the limits', () {
    test('is kept as the same instance, a long novel paragraph included', () {
      // A long novel paragraph (about 15,000 characters) with an
      // emphasised phrase in every sentence and a note reference.
      final spans = <TextSpanNode>[];
      while (spans.length < 600) {
        spans
          ..add(const TextRun('He walked on along the shore, '))
          ..add(
            const StyledSpan(TextSpanStyle.emphasis, [
              TextRun('without hurry'),
            ]),
          )
          ..add(const TextRun(', and the tide came in behind him. '));
      }
      spans.add(
        const NoteReferenceSpan(InternalLinkTarget('notes', 'n1'), [
          TextRun('1'),
        ]),
      );
      final p = ParagraphBlock(spans, anchorIds: const ['p1']);
      expect(blockCost(p).withinLimits, isTrue, reason: '${blockCost(p)}');
      expect(normaliseBlock(p).single, same(p));
      final c = _chapter([p, const HorizontalRuleBlock()]);
      expect(normaliseChapter(c), same(c));
    });
  });

  group('an over-limit paragraph', () {
    test('of equal adjacent spans is merged into one block, not split', () {
      final p = ParagraphBlock([
        for (var i = 0; i < 5000; i++)
          const StyledSpan(TextSpanStyle.strong, [TextRun('b ')]),
      ]);
      final out = normaliseBlock(p);
      expect(out, hasLength(1));
      expect(out.single.plainText, p.plainText);
      expect(blockCost(out.single).spans, 2);
    });

    test('of 100,000 alternating styles is split; every character keeps its '
        'style and the text is whole', () {
      final p = ParagraphBlock(
        [
          for (var i = 0; i < 50000; i++) ...[
            const StyledSpan(TextSpanStyle.strong, [TextRun('b')]),
            const StyledSpan(TextSpanStyle.emphasis, [TextRun('i ')]),
          ],
        ],
        anchorIds: const ['a', 'b'],
        layout: BlockLayout(indentSteps: 2),
      );
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      expect(_stylesPerChar(out), _stylesPerChar([p]));
      expect(
        _words(out.map((b) => b.plainText).join(' ')),
        _words(p.plainText),
      );
    });

    test('of a style per character is split, never inside a pair', () {
      final p = ParagraphBlock([
        for (var i = 0; i < 60000; i++)
          StyledSpan(TextSpanStyle.values[i % 4], [
            TextRun(String.fromCharCode(0x61 + i % 26)),
          ]),
      ]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      expect(_stylesPerChar(out), _stylesPerChar([p]));
    });

    test('of 20,000 links is split; every link covers its text', () {
      final p = ParagraphBlock([
        for (var i = 0; i < 20000; i++)
          LinkSpan(ExternalLinkTarget('https://example.org/$i'), [
            TextRun('l$i '),
          ]),
      ]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      for (final b in out) {
        expect(blockCost(b).links, lessThanOrEqualTo(_maxLinks));
      }
      expect(_targetsPerChar(out), _targetsPerChar([p]));
    });

    test('links with 10 KB addresses and one long link are kept whole', () {
      final url = 'https://example.org/${'x' * 10240}';
      final p = ParagraphBlock([
        for (var i = 0; i < _maxLinks + 10; i++)
          LinkSpan(ExternalLinkTarget(url), [TextRun('w$i ')]),
        LinkSpan(const InternalLinkTarget('c2', 'end'), [
          TextRun(_proseOf(_maxChars * 2)),
        ]),
      ]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      expect(_targetsPerChar(out), _targetsPerChar([p]));
    });

    test('of sentences is cut after a sentence end', () {
      final p = ParagraphBlock([TextRun(_proseOf(_maxChars * 3 + 17))]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      for (final b in out.take(out.length - 1)) {
        expect(b.plainText, matches(RegExp(r'[.?!]"? +$')), reason: 'cut');
      }
    });

    test('without sentence ends is cut after a space: the word count of the '
        'pieces is the word count of the block', () {
      final words = StringBuffer();
      for (var i = 0; words.length < _maxChars * 3; i++) {
        words.write('word$i ');
      }
      final p = ParagraphBlock([TextRun(words.toString())]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      for (final b in out.take(out.length - 1)) {
        expect(b.plainText, endsWith(' '));
      }
      expect(
        out.map((b) => _words(b.plainText)).reduce((a, b) => a + b),
        _words(p.plainText),
      );
    });

    test('a 200,000 character word is cut at the run limit', () {
      final p = ParagraphBlock([TextRun('W' * 200000)]);
      final out = normaliseBlock(p);
      _expectPieces(out, p);
      for (final b in out) {
        expect(longestUnbrokenRun(b.plainText), lessThanOrEqualTo(_maxRun));
      }
    });

    test('an Arabic run with combining marks, emoji with skin tones and ZWJ '
        'sequences are never cut inside a cluster', () {
      final runs = [
        // Arabic letters each carrying a fatha and a shadda.
        '\u0628\u064E\u0651' * 70000,
        // Hebrew with points.
        '\u05E9\u05C1\u05B8' * 70000,
        // Emoji (surrogate pairs) with a skin-tone modifier.
        '\u{1F44B}\u{1F3FD}' * 50000,
        // A family: man ZWJ woman ZWJ girl.
        '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}' * 30000,
        // Flags (regional indicator pairs).
        '\u{1F1EC}\u{1F1E7}' * 50000,
        // Decomposed Latin: e + combining acute.
        'e\u0301' * 100000,
      ];
      for (final run in runs) {
        final p = ParagraphBlock([TextRun(run)]);
        final out = normaliseBlock(p);
        _expectPieces(out, p);
        for (var i = 1; i < out.length; i++) {
          final t = out[i].plainText;
          final first = t.runes.first;
          final c = t.codeUnitAt(0);
          expect(c >= 0xDC00 && c <= 0xDFFF, isFalse, reason: 'low surrogate');
          expect(RegExp(r'^\p{M}', unicode: true).hasMatch(t), isFalse);
          expect(first == 0x200D, isFalse, reason: 'starts with ZWJ');
          expect(first >= 0x1F3FB && first <= 0x1F3FF, isFalse);
          final prev = out[i - 1].plainText;
          expect(prev.endsWith('\u200D'), isFalse, reason: 'ends with ZWJ');
        }
        // Flags stay pairs: every piece holds whole flags.
        if (run.startsWith('\u{1F1EC}')) {
          for (final b in out) {
            expect(b.plainText.runes.length.isEven, isTrue);
          }
        }
      }
    });

    test(
      'spans nested 1,000 deep convert without failing and keep the text',
      () {
        TextSpanNode nest(int depth) => depth == 0
            ? TextRun('deep ' * 20)
            : StyledSpan(TextSpanStyle.values[depth % 4], [
                nest(depth - 1),
                const TextRun('x '),
              ]);
        final p = ParagraphBlock([nest(1000)]);
        final out = normaliseBlock(p);
        expect(out.map((b) => b.plainText).join(), p.plainText);
        expect(_stylesPerChar(out), _stylesPerChar([p]));
      },
    );

    test('100,000 anchors stay on the first piece and an internal link to '
        'one still lands on the block that starts the old paragraph', () {
      final ids = [for (var i = 0; i < 100000; i++) 'a$i'];
      final p = ParagraphBlock([TextRun('W' * (_maxRun * 3))], anchorIds: ids);
      final c = _chapter([
        const ParagraphBlock([TextRun('Before.')]),
        p,
      ]);
      final n = normaliseChapter(c);
      expect(n.blocks.length, greaterThan(2));
      expect(n.blocks[1].anchorIds, ids);
      expect(n.blockOfAnchor('a99999'), 1);
      expect(c.blockOfAnchor('a99999'), 1);
    });

    test('a heading is split into headings of its level', () {
      final h = HeadingBlock(2, [TextRun('H' * (_maxRun * 2 + 1))]);
      final out = normaliseBlock(h);
      _expectPieces(out, h);
      expect(out.every((b) => (b as HeadingBlock).level == 2), isTrue);
    });
  });

  group('an over-limit container', () {
    test('preformatted text is cut after a line break', () {
      final lines = [for (var i = 0; i < _maxChars ~/ 10; i++) 'line $i'];
      final pre = PreformattedBlock('${lines.join('\n')}\n' * 3);
      final out = normaliseBlock(pre);
      _expectPieces(out, pre);
      for (final b in out.take(out.length - 1)) {
        expect((b as PreformattedBlock).text, endsWith('\n'));
      }
    });

    test('a quote is split between its children, which are split first', () {
      final big = ParagraphBlock([
        for (var i = 0; i < 3000; i++)
          LinkSpan(ExternalLinkTarget('https://example.org/$i'), [
            TextRun('l$i '),
          ]),
      ]);
      final q = BlockQuoteBlock(
        [
          const ParagraphBlock([TextRun('Quoted.')]),
          big,
        ],
        anchorIds: const ['q'],
      );
      final out = normaliseBlock(q);
      expect(out.length, greaterThan(1));
      expect(out.every((b) => b is BlockQuoteBlock), isTrue);
      expect(out.first.anchorIds, ['q']);
      for (final b in out) {
        expect(blockCost(b).withinLimits, isTrue);
      }
      final inner = [for (final b in out) ...(b as BlockQuoteBlock).blocks];
      expect(inner.first, q.blocks.first);
      expect(inner.skip(1).map((b) => b.plainText).join(), big.plainText);
      expect(_targetsPerChar(inner.skip(1).toList()), _targetsPerChar([big]));
    });

    test('a list is split between items and its numbering continues', () {
      final items = [
        for (var i = 0; i < 5000; i++)
          TextListItem([
            ParagraphBlock([
              LinkSpan(ExternalLinkTarget('https://example.org/$i'), [
                TextRun('item $i'),
              ]),
            ]),
          ]),
      ];
      final l = ListBlock(ordered: true, start: 3, items: items);
      final out = normaliseBlock(l);
      expect(out.length, greaterThan(1));
      var next = 3;
      final all = <TextListItem>[];
      for (final b in out) {
        b as ListBlock;
        expect(b.ordered, isTrue);
        expect(b.start, next);
        next += b.items.length;
        all.addAll(b.items);
        expect(blockCost(b).withinLimits, isTrue);
      }
      expect(all, items);
      expect(out.map((b) => b.plainText).join('\n'), l.plainText);
    });

    test('a table is split between rows', () {
      final rows = [
        for (var r = 0; r < 4000; r++)
          [
            TextTableCell([
              LinkSpan(ExternalLinkTarget('https://example.org/$r'), [
                TextRun('r$r'),
              ]),
            ]),
            TextTableCell([TextRun('cell $r')]),
          ],
      ];
      final t = TableBlock(rows);
      final out = normaliseBlock(t);
      expect(out.length, greaterThan(1));
      expect(out.map((b) => b.plainText).join('\n'), t.plainText);
      expect([for (final b in out) ...(b as TableBlock).rows], rows);
    });
  });

  group('hostile XHTML through the converter and the normaliser', () {
    const context = XhtmlDocumentContext(
      path: 'OEBPS/c1.xhtml',
      chapterId: 'c1',
      chapterIdOfPath: {'OEBPS/c1.xhtml': 'c1'},
    );
    String doc(String body) =>
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>T</title>'
        '</head><body>$body</body></html>';

    /// Converts [body], normalises the chapter and round-trips it through
    /// the cache codec; every block ends within the limits.
    TextChapter convert(String body) {
      final blocks = convertXhtml(doc(body), context).blocks;
      final chapter = normaliseChapter(_chapter(blocks));
      for (final b in chapter.blocks) {
        expect(blockCost(b).withinLimits, isTrue, reason: '${blockCost(b)}');
      }
      expect(decodeTextChapter(encodeTextChapter(chapter)), chapter);
      expect(
        chapter.blocks.map((b) => b.plainText).join(),
        blocks.map((b) => b.plainText).join(),
      );
      return chapter;
    }

    test('spans nested 1,000 deep are refused by the parser; 200 deep '
        'convert (nesting capped) and are split', () {
      String nested(int depth) {
        final open = [for (var i = 0; i < depth; i++) i.isEven ? '<b>' : '<i>'];
        final close = [
          for (var i = depth - 1; i >= 0; i--) i.isEven ? '</b>' : '</i>',
        ];
        return '<p>${open.join()}${'deep words here ' * 2000}${close.join()}</p>';
      }

      expect(
        () => convertXhtml(doc(nested(1000)), context),
        throwsA(isA<XmlException>()),
      );
      expect(convert(nested(200)).blocks.length, greaterThan(1));
    });

    test('alternating styles on every character', () {
      final b = StringBuffer('<p>');
      for (var i = 0; i < 30000; i++) {
        b.write(i.isEven ? '<b>x</b>' : '<i>y</i>');
      }
      convert('$b</p>');
    });

    test('100,000 anchors in one paragraph', () {
      final b = StringBuffer('<p>');
      for (var i = 0; i < 100000; i++) {
        b.write('<span id="a$i">w$i </span>');
      }
      final c = convert('$b</p><p><a href="#a0">to the first</a></p>');
      expect(c.blockOfAnchor('a0'), 0);
      for (final block in c.blocks) {
        expect(
          block.anchorIds.length,
          lessThanOrEqualTo(CompanionTextLimits.maxAnchorsPerBlock),
        );
      }
    });

    test('links with 10 KB addresses', () {
      final url = 'https://example.org/${'x' * 10240}';
      final b = StringBuffer('<p>');
      for (var i = 0; i < 500; i++) {
        b.write('<a href="$url$i">link $i</a> ');
      }
      final c = convert('$b</p>');
      for (final block in c.blocks) {
        expect(blockCost(block).links, lessThanOrEqualTo(_maxLinks));
      }
    });
  }, tags: 'security');

  group('reading positions', () {
    test('a place inside a split block names the same text in the piece '
        'that holds it; blocks after the split move by the pieces added', () {
      final big = ParagraphBlock([TextRun(_proseOf(_maxChars * 2 + 500))]);
      const after = ParagraphBlock([TextRun('After the long one.')]);
      final c = _chapter([
        const ParagraphBlock([TextRun('First.')]),
        big,
        after,
      ]);
      final n = normaliseChapter(c);
      final pieces = n.blocks.sublist(1, n.blocks.length - 1);
      expect(pieces.map((b) => b.plainText).join(), big.plainText);
      for (final offset in [
        0,
        1,
        _maxChars - 3,
        _maxChars + 7,
        big.plainText.length - 1,
      ]) {
        var start = 0;
        var k = 0;
        while (start + pieces[k].plainText.length <= offset) {
          start += pieces[k].plainText.length;
          k++;
        }
        final here = TextLocation(
          chapterIndex: 0,
          blockIndex: 1 + k,
          charOffset: offset - start,
        );
        expect(
          n.blocks[here.blockIndex].plainText.substring(here.charOffset) +
              pieces.skip(k + 1).map((b) => b.plainText).join(),
          big.plainText.substring(offset),
        );
      }
      expect(n.blocks.first, same(c.blocks.first));
      expect(n.blocks.last, same(after));
      expect(n.blocks.length, c.blocks.length + pieces.length - 1);
    });
  });

  group('the cache', () {
    late Directory tmp;
    late TextCacheStore store;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('golpo_block_limits');
      Directory('${tmp.path}/chapters').createSync();
      store = TextCacheStore(
        const IoImportFileSystem(),
        '${tmp.path}/chapters',
      );
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    final hostile = TextDocument(
      converterVersion: epubConverterVersion,
      title: 'Hostile',
      chapters: [
        const TextChapter(
          id: 'c0',
          title: 'Chapter I',
          blocks: [
            ParagraphBlock([TextRun('Before.')]),
          ],
        ),
        TextChapter(
          id: 'c1',
          title: 'Chapter II',
          blocks: [
            ParagraphBlock(
              [
                for (var i = 0; i < 20000; i++)
                  LinkSpan(const InternalLinkTarget('c0'), [TextRun('l$i ')]),
              ],
              anchorIds: const ['target'],
            ),
            const ParagraphBlock([
              LinkSpan(InternalLinkTarget('c1', 'target'), [TextRun('back')]),
            ]),
          ],
        ),
      ],
    );

    test(
      'is written normalised: chapter list, titles and match fingerprint '
      'unchanged; links to anchors inside the split block still land',
      () async {
        await store.write(hostile);
        final open = await store.open(currentVersion: epubConverterVersion);
        final manifest = (open as TextCacheReady).manifest;
        expect(manifest.chapters.map((c) => (c.id, c.title)), [
          ('c0', 'Chapter I'),
          ('c1', 'Chapter II'),
        ]);
        final read = await store.readChapter(manifest, 1);
        final chapter = (read as TextChapterReady).chapter;
        expect(chapter.blocks.length, manifest.chapters[1].blockCount);
        expect(chapter.blocks.length, greaterThan(2));
        for (final b in chapter.blocks) {
          expect(blockCost(b).withinLimits, isTrue);
        }
        expect(chapter.blockOfAnchor('target'), 0);
        expect(
          chapter.blocks
              .take(chapter.blocks.length - 1)
              .map((b) => b.plainText)
              .join(),
          hostile.chapters[1].blocks.first.plainText,
        );
        final titles = [for (final c in hostile.chapters) c.title];
        expect(
          matchFingerprint(
            audioTitles: const ['One', 'Two'],
            textTitles: [for (final c in manifest.chapters) c.title],
            noChapters: false,
          ),
          matchFingerprint(
            audioTitles: const ['One', 'Two'],
            textTitles: titles,
            noChapters: false,
          ),
        );
        expect(
          carryOver(titles, [for (final c in manifest.chapters) c.title]),
          [0, 1],
        );
      },
    );

    test('refuses a chapter written without the limits (an old or tampered '
        'cache) so it is rebuilt', () async {
      await store.write(hostile);
      final open = await store.open(currentVersion: epubConverterVersion);
      final manifest = (open as TextCacheReady).manifest;
      // Overwrite chapter 1 with the unnormalised blocks, and the manifest
      // with their count, as a tampered cache would.
      File('${tmp.path}/chapters/1.json')
          .writeAsBytesSync(encodeTextChapter(hostile.chapters[1]));
      File('${tmp.path}/chapters/manifest.json')
          .writeAsBytesSync(encodeTextManifest(hostile.manifest));
      final again = await store.open(currentVersion: epubConverterVersion);
      final tampered = (again as TextCacheReady).manifest;
      expect(tampered, isNot(manifest));
      final read = await store.readChapter(tampered, 1);
      expect(read, isA<TextChapterRebuildNeeded>());
      expect(
        (read as TextChapterRebuildNeeded).reason,
        TextCacheRebuildReason.corrupt,
      );
      expect(await store.readChapter(tampered, 0), isA<TextChapterReady>());
    });
  });

  group('every sample and generated book', () {
    // No real book comes near a limit: the normaliser changes nothing, so
    // the chapter lists, block indices (stored reading positions and
    // correction points) and word counts of linked books are unchanged by
    // the converter version bump.
    void expectUntouched(String name, List<TextChapter> chapters) {
      var longest = 0;
      for (final c in chapters) {
        expect(normaliseChapter(c), same(c), reason: '$name ${c.id}');
        for (final b in c.blocks) {
          if (b.plainText.length > longest) longest = b.plainText.length;
        }
      }
      expect(chapters, isNotEmpty, reason: name);
      printOnFailure('$name: longest block $longest characters');
    }

    final epubs = <String, Uint8List Function()>{
      'sample EPUB 3': sampleEpub3,
      'sample EPUB 2': sampleEpub2,
      'EPUB without navigation': epubWithoutNavigation,
      'EPUB with 500 contents entries': () => epubWithNavEntries(500),
      'floating styles EPUB': floatingStylesEpub,
      'fixed layout EPUB': fixedLayoutEpub,
    };
    for (final MapEntry(key: name, value: bytes) in epubs.entries) {
      test(name, () async {
        final converted = await convertEpubBytes(bytes());
        expectUntouched(name, converted.settledChapters);
      });
    }

    test('the sample MOBI and the generated MOBI books', () async {
      for (final (name, file) in [
        ('sample MOBI', sampleMobi()),
        ('generated MOBI', buildMobi(html: generatedHtml(paragraphs: 2000))),
      ]) {
        final opened = await MobiContainer.openBytes(file);
        final c = (opened as MobiOk<MobiContainer>).value;
        try {
          final r = await convertMobi6Content(c);
          expectUntouched(name, (r as MobiContentConverted).chapters);
        } finally {
          await c.close();
        }
      }
    });

    test('the TXT samples', () {
      final dir =
          '${findRepoRoot().path}/packages/golpo_core/test/fixtures/text_reader';
      for (final (name, text) in [
        (
          'harbour-lights.txt',
          File('$dir/harbour-lights.txt').readAsStringSync(),
        ),
        (
          'toc-and-headers.txt',
          File('$dir/toc-and-headers.txt').readAsStringSync(),
        ),
        ('no-headings.txt', File('$dir/no-headings.txt').readAsStringSync()),
        ('27 chapter headings', chapterHeadingsTxt()),
        ('hard wrapped', hardWrappedTxt()),
        ('no headings', noHeadingsTxt()),
      ]) {
        expectUntouched(name, convertTxt(text).chapters);
      }
    });
  });
}
