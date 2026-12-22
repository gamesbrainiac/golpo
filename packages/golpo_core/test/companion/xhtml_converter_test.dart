// The XHTML to text model converter (add-companion-texts task 2.4; design
// D4, D7; spec "EPUB rendering", "EPUB navigation and internal links") and
// the configured `package:xml` entry point it shares with the package
// reader (owner decision of 2026-12-22).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/epub_convert_support.dart';
import '../support/model_walk.dart';
import '../support/text_reader_fixtures.dart';

const _doc = 'OEBPS/text/c1.xhtml';

const _context = XhtmlDocumentContext(
  path: _doc,
  chapterId: 'c1',
  chapterIdOfPath: {'OEBPS/text/c1.xhtml': 'c1', 'OEBPS/text/c2.xhtml': 'c2'},
  imageOfPath: {'OEBPS/images/art.png': 'img/art.png'},
);

String _xhtml(String body, {String head = '', String prolog = ''}) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n$prolog'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops">'
    '<head><title>T</title>$head</head><body>$body</body></html>';

XhtmlConversion _convert(String body, {String head = ''}) =>
    convertXhtml(_xhtml(body, head: head), _context);

List<TextBlock> _blocks(String body) => _convert(body).blocks;

/// The single paragraph's spans.
List<TextSpanNode> _spans(String body) {
  final blocks = _blocks(body);
  expect(blocks, hasLength(1), reason: '$blocks');
  return (blocks.single as ParagraphBlock).spans;
}

TextRun _t(String text) => TextRun(text);

/// Every chapter survives the cache codec unchanged.
void _expectCacheRoundTrip(String id, List<TextBlock> blocks) {
  final chapter = TextChapter(id: id, title: 'T', blocks: blocks);
  expect(decodeTextChapter(encodeTextChapter(chapter)), chapter);
}

Matcher _xmlProblem(XmlProblem problem) =>
    throwsA(isA<XmlException>().having((e) => e.problem, 'problem', problem));

void main() {
  group('the package:xml entry point', () {
    test('the HTML5 named references decode from the built-in table', () {
      final root = parseXml(
        '<a>&nbsp;&mdash;&hellip;&eacute;&AMP;&notin;&lsquo;x&rsquo;</a>',
      );
      expect(root.text, '\u00A0\u2014\u2026\u00E9&\u2209\u2018x\u2019');
    });

    test('unknown names stay as visible text; nothing expands', () {
      final root = parseXml('<a>&bogus; &e; & alone &amp</a>');
      expect(root.text, '&bogus; &e; & alone &amp');
    });

    test('character references: NUL, surrogates and too-large are U+FFFD', () {
      final root = parseXml(
        '<a>&#65;&#x42;&#0;&#xD800;&#x110000;&#99999999;</a>',
      );
      expect(root.text, 'AB\uFFFD\uFFFD\uFFFD&#99999999;');
    });

    test('attribute values decode the same way', () {
      final root = parseXml('<a t="&mdash;&bogus;&#0;"/>');
      expect(root.attributes['t'], '\u2014&bogus;\uFFFD');
    });

    for (final MapEntry(key: what, value: prolog) in {
      'an internal entity': '<!DOCTYPE a [ <!ENTITY e "boom"> ]>',
      'an external entity':
          '<!DOCTYPE a [ <!ENTITY e SYSTEM "file:///etc/passwd"> ]>',
      'a parameter entity':
          '<!DOCTYPE a [ <!ENTITY % p SYSTEM "http://x.invalid/p"> %p; ]>',
      'an empty internal subset': '<!DOCTYPE a []>',
    }.entries) {
      test('a DOCTYPE with $what is refused, never honoured', () {
        expect(
          () => parseXml('$prolog<a>&e;</a>'),
          _xmlProblem(XmlProblem.dtd),
        );
        expect(
          () => parseXmlRecovering('$prolog<a>&e;</a>'),
          _xmlProblem(XmlProblem.dtd),
        );
      });
    }

    test('a bare external-ID DOCTYPE is skipped and never fetched', () {
      for (final doctype in [
        '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" '
            '"http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">',
        '<!DOCTYPE a SYSTEM "http://attacker.invalid/evil.dtd">',
        '<!DOCTYPE a SYSTEM "file:///etc/passwd">',
        '<!DOCTYPE a SYSTEM "a[b">',
      ]) {
        // An external entity named by the DTD would need the DTD; it stays
        // literal text.
        expect(parseXml('$doctype<a>&xxe;</a>').text, '&xxe;', reason: doctype);
      }
    });

    test('a DOCTYPE after the root and entity declarations are malformed', () {
      expect(
        () => parseXml('<a/><!DOCTYPE a SYSTEM "x">'),
        _xmlProblem(XmlProblem.malformed),
      );
      expect(
        () => parseXml('<a><!ENTITY x "y"></a>'),
        _xmlProblem(XmlProblem.malformed),
      );
    });

    test('limits hold while parsing', () {
      const tight = XmlLimits(
        maxChars: 100,
        maxDepth: 3,
        maxElements: 5,
        maxAttributes: 2,
      );
      expect(
        () => parseXml('<a>${'x' * 200}</a>', limits: tight),
        _xmlProblem(XmlProblem.tooLarge),
      );
      expect(
        () => parseXml('<a><a><a><a></a></a></a></a>', limits: tight),
        _xmlProblem(XmlProblem.tooDeep),
      );
      expect(
        () => parseXml('<a><b/><b/><b/><b/><b/></a>', limits: tight),
        _xmlProblem(XmlProblem.tooLarge),
      );
      expect(
        () => parseXml('<a x="1" y="2" z="3"/>', limits: tight),
        _xmlProblem(XmlProblem.tooLarge),
      );
      expect(
        () => parseXmlRecovering('<a><a><a><a>', limits: tight),
        _xmlProblem(XmlProblem.tooDeep),
      );
    });

    test('strict parsing refuses what is not well formed', () {
      for (final bad in [
        '<a><b></a></b>',
        '<a>',
        '<a/><b/>',
        '<a/>text',
        '<a x="1" x="2"/>',
        '<a>1 < 2</a>',
        '',
      ]) {
        expect(
          () => parseXml(bad),
          _xmlProblem(XmlProblem.malformed),
          reason: bad,
        );
      }
    });

    test('the tolerant parse repairs HTML habits and counts the repairs', () {
      final r = parseXmlRecovering(
        '<html><body><p>one<br>two<p>three</b></p>4 < 5</body>',
      );
      final body = r.root.child('body')!;
      expect(body.childrenNamed('p'), hasLength(1));
      expect(body.text, 'onetwothree4  5');
      expect(r.repairs, greaterThan(0));
    });

    test('the tolerant parse gives up past its error budget', () {
      expect(
        () => parseXmlRecovering(
          '<a>${'< ' * (CompanionTextLimits.maxXmlRecoveryErrors + 1)}</a>',
        ),
        _xmlProblem(XmlProblem.malformed),
      );
    });

    test(
      'lenient package habits it inherits: unquoted and bare attributes',
      () {
        // package:xml accepts these; nothing reads them as anything but text.
        final root = parseXml('<a b=c d/>');
        expect(root.attributes, {'b': 'c', 'd': ''});
      },
    );

    test('a document needs at most one short string per reference', () {
      final root = parseXml('<a>${'&mdash;&bogus;' * 50000}</a>');
      expect(root.text.length, 50000 * 8);
    });
  });

  group('structure', () {
    test('headings h1 to h6, paragraphs and rules', () {
      final blocks = _blocks(
        '<h1>One</h1><h2>Two</h2><h3>3</h3><h4>4</h4><h5>5</h5><h6>6</h6>'
        '<p>Text.</p><hr/><p>More.</p>',
      );
      expect(blocks, [
        HeadingBlock(1, [_t('One')]),
        HeadingBlock(2, [_t('Two')]),
        HeadingBlock(3, [_t('3')]),
        HeadingBlock(4, [_t('4')]),
        HeadingBlock(5, [_t('5')]),
        HeadingBlock(6, [_t('6')]),
        ParagraphBlock([_t('Text.')]),
        const HorizontalRuleBlock(),
        ParagraphBlock([_t('More.')]),
      ]);
    });

    test(
      'div, section and article are unwrapped; loose text is a paragraph',
      () {
        expect(
          _blocks(
            '<section><article><div>Loose <i>text</i><p>Para</p>tail</div>'
            '</article></section>',
          ),
          [
            ParagraphBlock([
              _t('Loose '),
              StyledSpan(TextSpanStyle.emphasis, [_t('text')]),
            ]),
            ParagraphBlock([_t('Para')]),
            ParagraphBlock([_t('tail')]),
          ],
        );
      },
    );

    test('block quotes hold blocks', () {
      expect(_blocks('<blockquote><p>A</p><p>B</p></blockquote>'), [
        BlockQuoteBlock([
          ParagraphBlock([_t('A')]),
          ParagraphBlock([_t('B')]),
        ]),
      ]);
    });

    test('lists nest; ol keeps its start; stray content is an item', () {
      final blocks = _blocks(
        '<ol start="3"><li>a</li><li>b<ul><li>c</li></ul></li></ol>'
        '<ul><li>x</li><ul><li>y</li></ul></ul>',
      );
      expect(blocks, [
        ListBlock(
          ordered: true,
          start: 3,
          items: [
            TextListItem([
              ParagraphBlock([_t('a')]),
            ]),
            TextListItem([
              ParagraphBlock([_t('b')]),
              ListBlock(
                ordered: false,
                items: [
                  TextListItem([
                    ParagraphBlock([_t('c')]),
                  ]),
                ],
              ),
            ]),
          ],
        ),
        ListBlock(
          ordered: false,
          items: [
            TextListItem([
              ParagraphBlock([_t('x')]),
            ]),
            TextListItem([
              ListBlock(
                ordered: false,
                items: [
                  TextListItem([
                    ParagraphBlock([_t('y')]),
                  ]),
                ],
              ),
            ]),
          ],
        ),
      ]);
    });

    test('a definition list is terms in bold followed by their details', () {
      expect(_blocks('<dl><dt>Term</dt><dd>Meaning</dd></dl>'), [
        ParagraphBlock([
          StyledSpan(TextSpanStyle.strong, [_t('Term')]),
        ]),
        ParagraphBlock([_t('Meaning')]),
      ]);
    });

    test('preformatted text keeps whitespace and line breaks', () {
      expect(_blocks('<pre>\n  a  b\n\tc<br/>d <b>e</b></pre>'), [
        const PreformattedBlock('  a  b\n\tc\nd e'),
      ]);
    });

    test('tables become rows of inline cells with a caption before', () {
      expect(
        _blocks(
          '<table><caption>Tides</caption><thead><tr><th>Day</th><th>High</th>'
          '</tr></thead><tbody><tr><td>Mon</td><td><p>6 <i>am</i></p><p>7 pm'
          '</p></td></tr><tr></tr></tbody></table>',
        ),
        [
          ParagraphBlock([_t('Tides')]),
          TableBlock([
            [
              TextTableCell([_t('Day')], header: true),
              TextTableCell([_t('High')], header: true),
            ],
            [
              TextTableCell([_t('Mon')]),
              TextTableCell([
                _t('6 '),
                StyledSpan(TextSpanStyle.emphasis, [_t('am')]),
                const LineBreakSpan(),
                _t('7 pm'),
              ]),
            ],
          ]),
        ],
      );
    });

    test('br is a line break inside a paragraph', () {
      expect(_spans('<p>one<br/>two</p>'), [
        _t('one'),
        const LineBreakSpan(),
        _t('two'),
      ]);
    });

    test('images of the manifest are image blocks with their alt text', () {
      final r = _convert(
        '<p>Before <img src="../images/art.png" alt=" The  art "/> after</p>'
        '<figure><img src="../images/art.png"/><figcaption>Fig. 1</figcaption>'
        '</figure>',
      );
      expect(r.blocks, [
        ParagraphBlock([_t('Before')]),
        const TextImageBlock(path: 'img/art.png', altText: 'The art'),
        ParagraphBlock([_t('after')]),
        const TextImageBlock(path: 'img/art.png'),
        ParagraphBlock([_t('Fig. 1')]),
      ]);
      expect(r.imagePaths, ['OEBPS/images/art.png']);
    });

    test('images outside the manifest, remote or inline are dropped', () {
      final r = _convert(
        '<p>x<img src="missing.png" alt="gone"/>'
        '<img src="https://tracker.example/pixel.gif" alt="t"/>'
        '<img src="data:image/png;base64,AAAA" alt="d"/>'
        '<img src="file:///etc/passwd" alt="f"/><img alt="none"/></p>',
      );
      expect(r.blocks, [
        ParagraphBlock([_t('x')]),
      ]);
      expect(r.imagePaths, isEmpty);
    });

    test('an SVG cover keeps only its image of the book', () {
      expect(
        _blocks(
          '<svg xmlns="http://www.w3.org/2000/svg" '
          'xmlns:xlink="http://www.w3.org/1999/xlink" aria-label="Cover">'
          '<text>SVG TEXT</text><image xlink:href="../images/art.png"/></svg>',
        ),
        [const TextImageBlock(path: 'img/art.png', altText: 'Cover')],
      );
    });

    test('MathML keeps only its alttext', () {
      expect(_spans('<p>So <math alttext="x squared"><mi>x</mi></math>.</p>'), [
        _t('So x squared .'),
      ]);
    });

    test('a block inside inline content splits the paragraph', () {
      expect(_blocks('<p><i>a<div>b</div>c</i></p>'), [
        ParagraphBlock([
          StyledSpan(TextSpanStyle.emphasis, [_t('a')]),
        ]),
        ParagraphBlock([
          StyledSpan(TextSpanStyle.emphasis, [_t('b')]),
        ]),
        ParagraphBlock([
          StyledSpan(TextSpanStyle.emphasis, [_t('c')]),
        ]),
      ]);
    });

    test('no body: the root is converted, the head never', () {
      final r = convertXhtml(
        '<html><head><title>Secret title</title></head><p>Body</p></html>',
        _context,
      );
      expect(r.blocks, [
        ParagraphBlock([_t('Body')]),
      ]);
    });
  });

  group('inline spans', () {
    test('emphasis, strong, sub and sup; code and span are unwrapped', () {
      expect(
        _spans(
          '<p><em>e</em><i>i</i><cite>c</cite><strong>s</strong><b>b</b>'
          'H<sub>2</sub>O x<sup>2</sup> <code>code</code> <span>sp</span></p>',
        ),
        [
          StyledSpan(TextSpanStyle.emphasis, [_t('e')]),
          StyledSpan(TextSpanStyle.emphasis, [_t('i')]),
          StyledSpan(TextSpanStyle.emphasis, [_t('c')]),
          StyledSpan(TextSpanStyle.strong, [_t('s')]),
          StyledSpan(TextSpanStyle.strong, [_t('b')]),
          _t('H'),
          StyledSpan(TextSpanStyle.subscript, [_t('2')]),
          _t('O x'),
          StyledSpan(TextSpanStyle.superscript, [_t('2')]),
          _t(' code sp'),
        ],
      );
    });

    test('nested styles nest; the same style inside itself does not', () {
      expect(_spans('<p><b>bold <i>both <b>still</b></i></b></p>'), [
        StyledSpan(TextSpanStyle.strong, [
          _t('bold '),
          StyledSpan(TextSpanStyle.emphasis, [_t('both still')]),
        ]),
      ]);
    });

    test('ruby keeps the base text with its reading in brackets', () {
      expect(_spans('<p><ruby>漢<rp>(</rp><rt>kan</rt><rp>)</rp></ruby></p>'), [
        _t('漢(kan)'),
      ]);
    });

    test('internal links resolve through the spine to chapter and anchor', () {
      final targets = modelTargets(
        _blocks(
          '<p><a href="c2.xhtml#sec%201">a</a> <a href="#here">b</a> '
          '<a href="c2.xhtml">c</a> <a href="c1.xhtml#x">d</a></p>',
        ),
      ).toList();
      expect(targets, [
        const InternalLinkTarget('c2', 'sec:20.1'),
        const InternalLinkTarget('c1', 'here'),
        const InternalLinkTarget('c2'),
        const InternalLinkTarget('c1', 'x'),
      ]);
    });

    test('external http(s) links are kept; anything else is plain text', () {
      final blocks = _blocks(
        '<p><a href="https://example.org/page">web</a> '
        '<a href="http://example.org/">old</a> '
        '<a href="mailto:a@b.c">mail</a> <a href="javascript:alert(1)">js</a> '
        '<a href="data:text/html,x">data</a> <a href="file:///etc">file</a> '
        '<a href="golpo://x">custom</a> <a href="//host/x">relative</a> '
        '<a href="https://user:pw@example.org/">userinfo</a> '
        '<a href="https://exa\u202Emple.org/">bidi</a> '
        '<a href="../../outside.xhtml">outside</a> '
        '<a href="notes.xhtml#n">not a chapter</a> <a href="#">hash</a> '
        '<a>no href</a></p>',
      );
      expect(modelTargets(blocks).toList(), [
        const ExternalLinkTarget('https://example.org/page'),
        const ExternalLinkTarget('http://example.org/'),
      ]);
      expect(
        blocks.single.plainText,
        'web old mail js data file custom relative userinfo bidi outside '
        'not a chapter hash no href',
      );
    });

    test('a link inside a link keeps only the outer one', () {
      expect(
        modelTargets(_blocks('<p><a href="#a">x<a href="#b">y</a></a></p>')),
        [const InternalLinkTarget('c1', 'a')],
      );
    });

    test('note references: epub:type, role, class and the sup pattern', () {
      final blocks = _blocks(
        '<p>a<a epub:type="noteref" href="c2.xhtml#n1">1</a> '
        'b<a role="doc-noteref" href="#n2">2</a> '
        'c<a class="fnanchor" href="#n3">[3]</a> '
        'd<a href="#n4"><sup>4</sup></a> '
        'e<sup><a href="#n5">5</a></sup> '
        'f<a href="#plain">a plain link</a></p>',
      );
      final spans = modelSpans(blocks).toList();
      expect(
        spans.whereType<NoteReferenceSpan>().map((s) => s.target).toList(),
        [
          const InternalLinkTarget('c2', 'n1'),
          const InternalLinkTarget('c1', 'n2'),
          const InternalLinkTarget('c1', 'n3'),
          const InternalLinkTarget('c1', 'n4'),
          const InternalLinkTarget('c1', 'n5'),
        ],
      );
      expect(spans.whereType<LinkSpan>().map((s) => s.target).toList(), [
        const InternalLinkTarget('c1', 'plain'),
      ]);
    });

    test(
      'a note reference without an anchor or outside the book is not one',
      () {
        final spans = modelSpans(
          _blocks(
            '<p><a epub:type="noteref" href="c2.xhtml">1</a>'
            '<a epub:type="noteref" href="https://example.org/#n">2</a></p>',
          ),
        ).toList();
        expect(spans.whereType<NoteReferenceSpan>(), isEmpty);
        expect(spans.whereType<LinkSpan>(), hasLength(2));
      },
    );

    test('footnote bodies are blocks carrying their anchors', () {
      final blocks = _blocks(
        '<p>Text<a epub:type="noteref" href="#fn1">1</a>.</p>'
        '<aside epub:type="footnote" id="fn1"><p>The note.</p></aside>',
      );
      expect(
        blocks.last,
        ParagraphBlock([_t('The note.')], anchorIds: ['fn1']),
      );
    });
  });

  group('anchors', () {
    test('ids become ASCII anchors on the top-level block that holds them', () {
      final blocks = _blocks(
        '<section id="ch1"><h1 id="t">T</h1></section>'
        '<blockquote id="q"><p id="inner">x<span id="s">y</span></p></blockquote>'
        '<p>z<a id="é 1"/></p><div id="end"/>',
      );
      expect(blocks.map((b) => b.anchorIds).toList(), [
        ['ch1', 't'],
        ['q', 'inner', 's'],
        [':e9.:20.1', 'end'],
      ]);
    });

    test('the mapping is injective and matches the model rule', () {
      final ids = [
        'a b',
        'a_b',
        'a:20.b',
        'a.b',
        'fn:1',
        'fn:3a.1',
        'é',
        'x' * 200,
        '${'x' * 200}y',
        'ü' * 60,
      ];
      final anchors = [for (final id in ids) epubAnchorId(id)!];
      expect(anchors.toSet(), hasLength(ids.length));
      for (final a in anchors) {
        expect(
          RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(a),
          isTrue,
          reason: a,
        );
      }
      expect(epubAnchorId('plain-id_1.2'), 'plain-id_1.2');
      expect(epubAnchorId(''), isNull);
    });

    test('links use the same mapping as ids; duplicates keep the first', () {
      final blocks = _blocks(
        '<p id="a b">one</p><p id="a b">two</p><p><a href="#a%20b">go</a></p>',
      );
      expect(blocks[0].anchorIds, [epubAnchorId('a b')]);
      expect(blocks[1].anchorIds, isEmpty);
      expect(
        modelTargets(blocks).single,
        InternalLinkTarget('c1', epubAnchorId('a b')),
      );
    });

    test('anchors after the last block join it; at most 64 per block', () {
      final ids = [for (var i = 0; i < 70; i++) '<a id="k$i"/>'].join();
      final blocks = _blocks('<p>first</p><p>$ids second</p><span id="tail"/>');
      expect(
        blocks[1].anchorIds,
        hasLength(CompanionTextLimits.maxAnchorsPerBlock),
      );
      _expectCacheRoundTrip('c1', blocks);
    });
  });

  group('whitespace', () {
    test('runs collapse; ends and line-break edges are trimmed', () {
      expect(
        _spans('<p>\n  Hello,\t <i> wide </i>\n world <br/>  next  </p>'),
        [
          _t('Hello, '),
          StyledSpan(TextSpanStyle.emphasis, [_t('wide ')]),
          _t('world'),
          const LineBreakSpan(),
          _t('next'),
        ],
      );
    });

    test('non-breaking spaces are kept inside text', () {
      expect(_spans('<p>a&nbsp;&nbsp;b</p>'), [_t('a\u00A0\u00A0b')]);
    });

    test('no empty paragraphs, even of spaces, nbsp or line breaks', () {
      expect(
        _blocks(
          '<p> </p><p>&nbsp;</p><p><br/><br/></p><p><i> </i></p><h2></h2>'
          '<div>\n</div><p>kept</p>',
        ),
        [
          ParagraphBlock([_t('kept')]),
        ],
      );
    });

    test('control characters are removed', () {
      expect(_spans('<p>a&#1;b\u0007c</p>'), [_t('abc')]);
    });
  });

  group('limits', () {
    test('quotes and lists nest at most to the model depth', () {
      final deep = '${'<blockquote>' * 40}<p>deep</p>${'</blockquote>' * 40}';
      final lists = '${'<ul><li>' * 40}item${'</li></ul>' * 40}';
      final blocks = _blocks(deep + lists);
      _expectCacheRoundTrip('c1', blocks);
      expect(blocks.first.plainText, 'deep');
      expect(blocks.last.plainText, 'item');
    });

    test('inline styles nest at most to the span limit', () {
      final deep = '${'<i><b>' * 30}x${'</b></i>' * 30}';
      final blocks = _blocks('<p>$deep</p>');
      _expectCacheRoundTrip('c1', blocks);
      expect(blocks.single.plainText, 'x');
    });

    test('a chapter over the text limit is cut short, typed', () {
      final para = '<p>${'word ' * 2000}</p>';
      const count = CompanionTextLimits.maxXhtmlChapterChars ~/ 10000 + 10;
      final r = convertXhtml(_xhtml(para * count), _context);
      expect(r.truncated, isTrue);
      expect(r.blocks.length, lessThan(count));
      expect(r.warnings.any((w) => w.contains('cut short')), isTrue);
    });

    test('a document over the size limit is refused before parsing', () {
      expect(
        () => convertXhtml(
          ' ' * (CompanionTextLimits.maxXhtmlDocumentBytes + 1),
          _context,
        ),
        _xmlProblem(XmlProblem.tooLarge),
      );
    });

    test('tables are cut to the row and column limits', () {
      final row = '<tr>${'<td>c</td>' * 120}</tr>';
      final r = _convert('<table>$row$row</table>');
      final table = r.blocks.single as TableBlock;
      expect(table.rows.first, hasLength(CompanionTextLimits.maxTableColumns));
      expect(r.warnings, isNotEmpty);
    });
  });

  group('robustness', () {
    test('the output is deterministic', () {
      const body =
          '<h1 id="a">A</h1><p>x<a href="#a">y</a><img src="../images/art.png"/>'
          '</p><ul><li>z</li></ul>';
      expect(_blocks(body), _blocks(body));
    });

    test('a document that is not well formed is read tolerantly', () {
      final r = convertXhtml(
        '<html><body><p>One<br>two<p>Three &copy; <b>bold</p></body></html>',
        _context,
      );
      expect(r.blocks.map((b) => b.plainText).toList(), [
        'One\ntwo',
        'Three \u00A9 bold',
      ]);
      expect(r.repairs, greaterThan(0));
      expect(r.warnings.single, contains('not well-formed'));
    });

    test('a document the tolerant parse cannot read is malformed', () {
      expect(
        () => convertXhtml('just text, no markup', _context),
        _xmlProblem(XmlProblem.malformed),
      );
    });

    test('odd but well-formed input never throws', () {
      for (final body in [
        '',
        '<table/>',
        '<ul/>',
        '<ol start="-5"><li>x</li></ol>',
        '<ol start="99999999999999999999"><li>x</li></ol>',
        '<a href=""/>',
        '<img/>',
        '<pre/>',
        '<ruby/>',
        '<unknown><deeper>text</deeper></unknown>',
        '<p>${'<a id="x"/>' * 10}</p>',
      ]) {
        final blocks = _blocks(body);
        _expectCacheRoundTrip('c1', blocks);
      }
    });
  });

  group('EPUB books', () {
    test('the Gutenberg-style sample: spine order, notes and images', () async {
      final epub = await convertEpubBytes(sampleEpub3());
      final r = epub.result as EpubContentConverted;
      expect(r.failures, isEmpty);
      expect(r.chapterRefs, [
        const TextChapterRef(id: 'c1', title: 'The Harbour', blockCount: 3),
        const TextChapterRef(id: 'c2', title: 'The Lamp', blockCount: 4),
        const TextChapterRef(id: 'c3', title: 'The Letter', blockCount: 3),
      ]);
      final c1 = r.chapters[0].blocks;
      expect(
        c1[1],
        ParagraphBlock([
          _t('The boats came in at '),
          StyledSpan(TextSpanStyle.emphasis, [_t('dusk')]),
          _t('.'),
        ]),
      );
      final note = modelSpans(c1).whereType<NoteReferenceSpan>().single;
      expect(note.target, const InternalLinkTarget('c3', 'n1'));
      expect(r.chapters[2].blockOfAnchor('n1'), 2);
      expect(
        r.chapters[1].blocks.last,
        const TextImageBlock(path: 'img/img.png', altText: 'A lighthouse'),
      );
      expect(r.images.single.archivePath, 'OEBPS/lighthouse.png');
      for (final c in r.chapters) {
        _expectCacheRoundTrip(c.id, c.blocks);
      }
      final doc = r.document(epub.package);
      expect(doc.converterVersion, epubConverterVersion);
      expect(doc.title, 'Harbour Lights');
      expect(doc.manifest.chapters, r.chapterRefs);
    });

    test('EPUB 2 converts like EPUB 3', () async {
      final r =
          (await convertEpubBytes(sampleEpub2())).result
              as EpubContentConverted;
      expect(r.chapters.map((c) => c.blocks.map((b) => b.plainText)).toList(), [
        ['First', 'The first chapter.'],
        ['Second', 'The second chapter.'],
      ]);
    });

    test('a non-linear document is not a chapter', () async {
      final r =
          (await convertEpubBytes(epubWithoutNavigation())).result
              as EpubContentConverted;
      expect(r.chapters.map((c) => c.id), ['c1', 'c2', 'c3']);
    });

    test(
      'fixed layout: reflowable chapters, images in reading order',
      () async {
        final epub = await convertEpubBytes(fixedLayoutEpub());
        expect(epub.package.fixedLayout, isTrue);
        final r = epub.result as EpubContentConverted;
        expect(r.chapters[0].blocks, [
          ParagraphBlock([_t('Words on the first page.')]),
          const TextImageBlock(path: 'img/img.png', altText: 'Page art'),
        ]);
        expect(r.chapters[1].blocks, [
          ParagraphBlock([_t('Words on the second page.')]),
        ]);
      },
    );

    test('a bad chapter fails alone; the rest of the book converts', () async {
      final epub = await convertEpubBytes(
        epubWithChapters({
          'good': '<html><body><p>Fine.</p></body></html>',
          'bad': 'not markup at all',
          'deep':
              '<html><body>${'<div>' * 300}x${'</div>' * 300}</body></html>',
        }),
      );
      final r = epub.result as EpubContentConverted;
      expect(r.chapters.map((c) => c.blocks.length), [1, 0, 0]);
      expect(r.failures.map((f) => (f.chapterId, f.problem)), [
        ('bad', EpubChapterProblem.malformed),
        ('deep', EpubChapterProblem.tooDeep),
      ]);
    });

    test('links between chapters resolve through the spine', () async {
      final epub = await convertEpubBytes(
        epubWithChapters({
          'one':
              '<html><body><p><a href="two.xhtml#s%C3%A9c">to two</a></p>'
              '</body></html>',
          'two': '<html><body><h1 id="séc">Two</h1></body></html>',
        }),
      );
      final r = epub.result as EpubContentConverted;
      final target =
          modelTargets(r.chapters[0].blocks).single as InternalLinkTarget;
      expect(target.chapterId, 'two');
      expect(r.chapters[1].blockOfAnchor(target.anchorId!), 0);
    });
  });
}
