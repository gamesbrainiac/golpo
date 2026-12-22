// Link, footnote and anchor resolution (add-companion-texts task 2.6;
// design D4, D7; spec "EPUB navigation and internal links", "External
// link").
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/epub_convert_support.dart';
import '../support/model_walk.dart';

String _doc(String body) =>
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops"><body>$body</body></html>';

Iterable<TextSpanNode> _allSpans(List<TextSpanNode> spans) sync* {
  for (final s in spans) {
    yield s;
    switch (s) {
      case StyledSpan(:final children) ||
          LinkSpan(:final children) ||
          NoteReferenceSpan(:final children):
        yield* _allSpans(children);
      default:
        break;
    }
  }
}

List<TextSpanNode> _spansOf(TextChapter c) => [
  for (final b in c.blocks)
    if (b is ParagraphBlock) ..._allSpans(b.spans),
];

List<InternalLinkTarget> _internal(TextChapter c) => [
  for (final s in _spansOf(c))
    if (s is LinkSpan && s.target is InternalLinkTarget)
      s.target as InternalLinkTarget,
];

Future<List<TextChapter>> _convert(Map<String, String> chapters) async {
  final epub = await convertEpubBytes(epubWithChapters(chapters));
  return convertedChapters(epub);
}

TextChapter _chapter(String id, List<TextBlock> blocks) =>
    TextChapter(id: id, title: id, blocks: blocks);

void main() {
  group('EPUB links', () {
    test(
      'a link to a missing anchor becomes plain text and is counted',
      () async {
        final epub = await convertEpubBytes(
          epubWithChapters({
            'c1': _doc('<p>See <a href="#nope">there</a> now.</p>'),
          }),
        );
        final result = epub.result as EpubContentConverted;
        expect(result.brokenLinkCount, 1);
        expect(result.failures, isEmpty);
        expect(result.warnings.join(), contains('missing targets'));
        final chapter = result.chapters.single;
        expect(_spansOf(chapter).whereType<LinkSpan>(), isEmpty);
        expect(chapter.blocks.single.plainText, 'See there now.');
      },
    );

    test(
      'chapter links, fragments, relative paths and encoding resolve',
      () async {
        final chapters = await _convert({
          'c1': _doc(
            '<p id="top">'
            '<a href="c2.xhtml">whole</a> '
            '<a href="./c2.xhtml#Sec%201">encoded</a> '
            '<a href="../OEBPS/c2.xhtml#deep">relative</a> '
            '<a href="#top">self</a> '
            '<a href="c2.xhtml#sec">case</a></p>',
          ),
          'c2': _doc('<h2 id="Sec 1">S</h2><p id="deep">D</p>'),
        });
        final index = TextAnchorIndex.build(chapters);
        final targets = _internal(chapters[0]);
        // Whole chapter, encoded fragment, relative path, self; the
        // differently-cased fragment is a different (missing) id.
        expect(targets, hasLength(4));
        expect(index.locate(targets[0]), const TextLocation(chapterIndex: 1));
        expect(
          index.locate(targets[1]),
          const TextLocation(chapterIndex: 1, blockIndex: 0),
        );
        expect(
          index.locate(targets[2]),
          const TextLocation(chapterIndex: 1, blockIndex: 1),
        );
        expect(index.locate(targets[3]), const TextLocation(chapterIndex: 0));
      },
    );

    test(
      'links into a non-linear or unknown document are plain text',
      () async {
        final chapters = await _convert({
          'c1': _doc(
            '<p><a href="nowhere.xhtml">x</a> '
            '<a href="c1.xhtml#missing">y</a></p>',
          ),
        });
        expect(_internal(chapters.single), isEmpty);
      },
    );

    test('anchors dropped by a failed chapter break links to it', () {
      final r = resolveBookLinks([
        _chapter('c1', [
          const ParagraphBlock([
            LinkSpan(InternalLinkTarget('c2', 'a'), [TextRun('x')]),
            LinkSpan(InternalLinkTarget('c2'), [TextRun('y')]),
          ]),
        ]),
        _chapter('c2', const []),
      ]);
      expect(r.brokenLinks, 1);
      final spans = (r.chapters[0].blocks.single as ParagraphBlock).spans;
      expect(spans.whereType<LinkSpan>().single.plainText, 'y');
    });

    test('resolution is idempotent and deterministic', () async {
      final source = {
        'c1': _doc(
          '<p><a href="#a">a</a><a href="#z">z</a></p><p id="a">A</p>',
        ),
      };
      final one = await _convert(source);
      final two = await _convert(source);
      expect(one, two);
      final again = resolveBookLinks(one);
      expect(again.chapters, one);
      expect(again.brokenLinks, 0);
    });

    test('ten thousand links resolve through the index', () {
      final blocks = [
        for (var i = 0; i < 10000; i++)
          ParagraphBlock(
            [
              LinkSpan(InternalLinkTarget('c', 'a${(i * 7) % 10000}'), [
                TextRun('$i'),
              ]),
              // Every tenth link is dangling.
              if (i % 10 == 0)
                LinkSpan(InternalLinkTarget('c', 'gone$i'), const [
                  TextRun('g'),
                ]),
            ],
            anchorIds: ['a$i'],
          ),
      ];
      final r = resolveBookLinks([_chapter('c', blocks)]);
      expect(r.brokenLinks, 1000);
      expect(r.chapters.single.blocks, hasLength(10000));
    });
  });

  group('footnotes', () {
    final book = {
      'c1': _doc(
        '<p>Text<a epub:type="noteref" href="notes.xhtml#n1">1</a> and '
        '<a epub:type="noteref" href="notes.xhtml#n9">9</a>.</p>',
      ),
      'notes': _doc(
        '<aside epub:type="footnote" id="n1"><p>First note '
        '<a href="c1.xhtml#back">\u21A9</a></p></aside>'
        '<aside id="n2"><p>Second.</p></aside>',
      ),
    };

    test('a reference resolves to its body in an endnotes chapter', () async {
      final chapters = await _convert(book);
      final refs = _spansOf(chapters[0]).whereType<NoteReferenceSpan>();
      // The reference to the missing note degraded to text.
      expect(refs, hasLength(1));
      final index = TextAnchorIndex.build(chapters);
      final body = index.noteBody(refs.single.target)!;
      expect(body.location, const TextLocation(chapterIndex: 1));
      expect(body.blocks.map((b) => b.plainText).join(), 'First note');
      expect(chapters[0].blocks.single.plainText, 'Text1 and 9.');
    });

    test('the backlink is removed from the note body', () async {
      final chapters = await _convert(book);
      expect(modelStrings(chapters[1].blocks), isNot(contains('\u21A9')));
    });

    test('a cyclic note reference terminates and is not followed', () {
      const self = InternalLinkTarget('c', 'n');
      final chapters = [
        _chapter('c', [
          const ParagraphBlock(
            [
              NoteReferenceSpan(self, [TextRun('1')]),
              TextRun(' loop'),
            ],
            anchorIds: ['n'],
          ),
        ]),
      ];
      final r = resolveBookLinks(chapters);
      expect(r.brokenNotes, 0);
      final body = TextAnchorIndex.build(r.chapters).noteBody(self)!;
      expect(
        _allSpans((body.blocks.single as ParagraphBlock).spans)
            .whereType<NoteReferenceSpan>(),
        isEmpty,
      );
      expect(body.blocks.single.plainText, '1 loop');
    });

    test('a note that is too large is not shown in place', () {
      final big = 'x' * (CompanionTextLimits.maxNoteBodyChars + 1);
      final index = TextAnchorIndex.build([
        _chapter('c', [
          ParagraphBlock([TextRun(big)], anchorIds: const ['n']),
        ]),
      ]);
      expect(index.noteBody(const InternalLinkTarget('c', 'n')), isNull);
    });

    test('a note body ends at the next anchored block and is bounded', () {
      final index = TextAnchorIndex.build([
        _chapter('c', [
          const ParagraphBlock([TextRun('a')], anchorIds: ['n1']),
          const ParagraphBlock([TextRun('b')]),
          const ParagraphBlock([TextRun('c')], anchorIds: ['n2']),
        ]),
      ]);
      expect(
        index.noteBody(const InternalLinkTarget('c', 'n1'))!.blocks,
        hasLength(2),
      );
      expect(index.noteBody(const InternalLinkTarget('c', 'nope')), isNull);
    });
  });

  group('anchor lookup', () {
    test('the first block with an anchor owns it; missing is null', () {
      final index = TextAnchorIndex.build([
        _chapter('a', const [
          ParagraphBlock([TextRun('x')], anchorIds: ['k']),
          ParagraphBlock([TextRun('y')], anchorIds: ['k', 'm']),
        ]),
        _chapter('b', const []),
      ]);
      expect(index.resolve('a', 'k'), const TextLocation(chapterIndex: 0));
      expect(
        index.resolve('a', 'm'),
        const TextLocation(chapterIndex: 0, blockIndex: 1),
      );
      expect(index.resolve('a', 'z'), isNull);
      expect(index.resolve('b'), const TextLocation(chapterIndex: 1));
      expect(index.resolve('q'), isNull);
      expect(index.anchorCount, 2);
    });
  });

  group('external links', () {
    test('https and http with a host are web links to confirm', () {
      final i = classifyExternalLink('https://Example.org/page?q=1');
      expect(i.kind, ExternalLinkKind.web);
      expect(i.canOpen, isTrue);
      expect(i.host, 'example.org');
      expect(i.secure, isTrue);
      expect(i.address, 'https://Example.org/page?q=1');
      expect(i.internationalizedHost, isFalse);
      expect(classifyExternalLink('http://example.org').secure, isFalse);
    });

    test('other schemes, user info and control characters are blocked', () {
      for (final bad in [
        'mailto:a@b.org',
        'tel:+123',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'https://user:pw@example.org/',
        'https:///nohost',
        'https://exa\u202Emple.org/',
        'https://${'a' * 2100}.org/',
        'page.html',
      ]) {
        expect(classifyExternalLink(bad).canOpen, isFalse, reason: bad);
      }
    });

    test('punycode and mixed-script hosts are flagged', () {
      expect(
        classifyExternalLink('https://xn--mnchen-3ya.de/')
            .internationalizedHost,
        isTrue,
      );
      final mixed = classifyExternalLink('https://p\u0430ypal.com/');
      expect(mixed.internationalizedHost, isTrue);
      expect(mixed.mixedScriptHost, isTrue);
      expect(
        classifyExternalLink('https://paypal.com/').mixedScriptHost,
        isFalse,
      );
    });
  });
}
