// Tests of the MOBI 6 converter (add-companion-texts task 2.8): each table
// of contents source against golden chapter lists, filepos links, images by
// recindex, encodings, loose and hostile markup, KF8 and PalmDOC files, and
// seeded mutation fuzzing of the markup tokenizer and the INDX parser.
//
// Golden files live in test/fixtures/text_reader/golden/mobi-*.chapters.json
// and are rewritten only with GOLDEN_UPDATE=1.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/mobi_fixtures.dart';
import '../support/model_walk.dart';

final _golden =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/text_reader/golden';

Future<MobiContentResult> _result(Uint8List file) async {
  final opened = await MobiContainer.openBytes(file);
  expect(opened, isA<MobiOk<MobiContainer>>(), reason: '$opened');
  final c = (opened as MobiOk<MobiContainer>).value;
  try {
    return await convertMobi6Content(c);
  } finally {
    await c.close();
  }
}

Future<MobiContentConverted> _convert(Uint8List file) async {
  final r = await _result(file);
  expect(r, isA<MobiContentConverted>(), reason: '$r');
  return r as MobiContentConverted;
}

String _chaptersJson(MobiContentConverted d) {
  String first(TextChapter c) {
    final t = c.blocks
        .map((b) => b.plainText.replaceAll('\n', ' ').trim())
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    return t.length > 40 ? t.substring(0, 40) : t;
  }

  final list = [
    for (final c in d.chapters)
      {
        'id': c.id,
        'title': c.title,
        'blocks': c.blocks.length,
        'first': first(c),
      },
  ];
  return '${const JsonEncoder.withIndent('  ').convert({'title': d.title, 'source': d.tocSource.name, 'chapters': list})}\n';
}

void _expectGolden(String name, MobiContentConverted d) {
  final file = File('$_golden/mobi-$name.chapters.json');
  final json = _chaptersJson(d);
  if (Platform.environment['GOLDEN_UPDATE'] == '1') {
    file.writeAsStringSync(json);
  }
  expect(file.existsSync(), isTrue, reason: 'no golden file ${file.path}');
  expect(json, file.readAsStringSync());
}

List<String> _titles(MobiContentConverted d) => [
  for (final c in d.chapters) c.title,
];

List<TextBlock> _all(MobiContentConverted d) => [
  for (final c in d.chapters) ...c.blocks,
];

/// The structural rules every conversion keeps.
void _expectWellFormed(MobiContentConverted d) {
  final ids = <String>{};
  for (final c in d.chapters) {
    expect(ids.add(c.id), isTrue, reason: 'duplicate chapter ${c.id}');
    expect(RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(c.id), isTrue);
    expect(c.blocks, isNotEmpty, reason: 'chapter ${c.id} is empty');
    expect(c.title, isNotEmpty);
    expect(c.title.length, lessThanOrEqualTo(200));
    expect(
      c.title.contains(RegExp(r'[\x00-\x1F\x7F]')),
      isFalse,
      reason: c.title,
    );
    final anchors = <String>{};
    for (final b in c.blocks) {
      for (final a in b.anchorIds) {
        expect(anchors.add(a), isTrue, reason: 'anchor $a twice in ${c.id}');
      }
    }
    for (final t in modelTargets(c.blocks)) {
      if (t is InternalLinkTarget) {
        final target = d.chapters.firstWhere((x) => x.id == t.chapterId);
        expect(target.blockOfAnchor(t.anchorId!), isNotNull, reason: '$t');
      }
    }
  }
  // Every block survives a cache round trip.
  for (final c in d.chapters) {
    expect(decodeTextChapter(encodeTextChapter(c)), c);
  }
}

String _para(int n, [String topic = 'the harbour']) =>
    '<p>Paragraph $n tells of $topic, the boats and the long grey evening '
    'by the water, with gulls and rope and tar.</p>';

String _body(int paragraphs, [String topic = 'the harbour']) =>
    [for (var i = 1; i <= paragraphs; i++) _para(i, topic)].join();

/// A novel with a title page, a contents page and three chapters (the
/// first under a part heading), each opening on a page break.
String _novel({bool guide = false, bool contentsLinks = true}) => withFilepos(
  '<html><head><guide>'
  '${guide ? '<reference type="toc" title="Table of Contents" filepos={{pos:toc}} />' : ''}'
  '</guide></head><body>'
  '<h1>THE HARBOUR BOOK</h1><p>A Golpo test novel.</p>'
  '<mbp:pagebreak/>{{at:toc}}<h2>Contents</h2>'
  '${contentsLinks ? '<p><a filepos={{pos:p1}}>Part One</a></p>'
            '<p><a filepos={{pos:c1}}>Chapter 1. Arrival</a></p>'
            '<p><a filepos={{pos:c2}}>Chapter 2. The Storm</a></p>'
            '<p><a filepos={{pos:c3}}>Chapter 3. Home</a></p>' : ''}'
  '<mbp:pagebreak/>{{at:p1}}<h1>Part One</h1>{{at:c1}}<h2>Chapter 1. Arrival</h2>'
  '${_body(4)}'
  '<mbp:pagebreak/>{{at:c2}}<h2>Chapter 2. The Storm</h2>${_body(5, 'the storm')}'
  '<mbp:pagebreak/>{{at:c3}}<h2>Chapter 3. Home</h2>${_body(3, 'home')}'
  '</body></html>',
);

void main() {
  group('table of contents sources', () {
    test(
      'NCX index entries become chapters, nested entries flattened',
      () async {
        final html = _novel();
        final d = await _convert(
          buildMobi(
            html: html,
            title: 'The Harbour Book',
            indxRecords: buildNcxIndex([
              (byteOffsetOf(html, '<h1>Part One'), 'Part One', 0),
              (byteOffsetOf(html, '<h2>Chapter 1.'), 'Chapter 1. Arrival', 1),
              (byteOffsetOf(html, '<h2>Chapter 2.'), 'Chapter 2. The Storm', 1),
              (byteOffsetOf(html, '<h2>Chapter 3.'), 'Chapter 3. Home', 1),
            ]),
          ),
        );
        expect(d.tocSource, MobiTocSource.ncx);
        expect(_titles(d), [
          'Front matter',
          'Part One',
          'Chapter 1. Arrival',
          'Chapter 2. The Storm',
          'Chapter 3. Home',
        ]);
        _expectWellFormed(d);
        _expectGolden('ncx', d);
      },
    );

    test(
      'entries at one offset share a chapter titled parent: child',
      () async {
        final html = withFilepos(
          '<body><p>Title page</p><mbp:pagebreak/>{{at:a}}<h1>Part One</h1>'
          '<h2>Chapter 1</h2>${_body(2)}<mbp:pagebreak/><h2>Chapter 2</h2>'
          '${_body(2)}</body>',
        );
        final at = byteOffsetOf(html, '<h1>Part One');
        final d = await _convert(
          buildMobi(
            html: html,
            indxRecords: buildNcxIndex([
              (at, 'Part One', 0),
              (at, 'Chapter 1', 1),
              (byteOffsetOf(html, '<h2>Chapter 2'), 'Chapter 2', 1),
            ]),
          ),
        );
        expect(_titles(d), [
          'Front matter',
          'Part One: Chapter 1',
          'Chapter 2',
        ]);
        _expectWellFormed(d);
      },
    );

    test('the guide contents page gives the chapters by its links', () async {
      final d = await _convert(
        buildMobi(html: _novel(guide: true), title: 'The Harbour Book'),
      );
      expect(d.tocSource, MobiTocSource.contentsPage);
      expect(_titles(d), [
        'Front matter',
        'Part One',
        'Chapter 1. Arrival',
        'Chapter 2. The Storm',
        'Chapter 3. Home',
      ]);
      _expectWellFormed(d);
      _expectGolden('contents-page', d);
    });

    test('a broken NCX index falls back to the contents page', () async {
      final index = buildNcxIndex([(10, 'X', 0)]);
      index[0][0x50] = 0; // breaks nothing the reader needs...
      index[0].setRange(0xC0, 0xC4, 'XXXX'.codeUnits); // ...but no TAGX
      final d = await _convert(
        buildMobi(html: _novel(guide: true), indxRecords: index),
      );
      expect(d.tocSource, MobiTocSource.contentsPage);
      expect(d.warnings.join(), contains('NCX'));
    });

    test('without contents: page breaks plus headings', () async {
      final d = await _convert(
        buildMobi(
          html: _novel(contentsLinks: false),
          title: 'The Harbour Book',
        ),
      );
      expect(d.tocSource, MobiTocSource.pageBreaksAndHeadings);
      expect(_titles(d), [
        'THE HARBOUR BOOK',
        'Contents',
        'Part One: Chapter 1. Arrival',
        'Chapter 2. The Storm',
        'Chapter 3. Home',
      ]);
      _expectWellFormed(d);
      _expectGolden('page-breaks-and-headings', d);
    });

    test('headings alone split chapters at the most frequent level', () async {
      final html =
          '<body><h1>The Book</h1><p>Opening words of the book.</p>'
          '<h2>One</h2>${_body(2)}<h3>A section</h3>${_body(1)}'
          '<h2>Two</h2>${_body(2)}<h2>Three</h2>${_body(2)}</body>';
      final d = await _convert(buildMobi(html: html));
      expect(d.tocSource, MobiTocSource.pageBreaksAndHeadings);
      expect(_titles(d), ['The Book', 'One', 'Two', 'Three']);
      _expectWellFormed(d);
    });

    test('no structure: the TXT heading heuristics', () async {
      final b = StringBuffer('<body><p>A TINY SERIAL</p>');
      for (final n in ['I', 'II', 'III', 'IV']) {
        b.write('<p>CHAPTER $n.</p>${_body(2)}');
      }
      b.write('</body>');
      final d = await _convert(buildMobi(html: b.toString(), title: 'Serial'));
      expect(d.tocSource, MobiTocSource.headingHeuristics);
      expect(_titles(d), [
        'CHAPTER I.',
        'CHAPTER II.',
        'CHAPTER III.',
        'CHAPTER IV.',
      ]);
      // The short title line before the first heading joins chapter one.
      expect(d.chapters.first.blocks.first.plainText, 'A TINY SERIAL');
      _expectWellFormed(d);
      _expectGolden('heading-heuristics', d);
    });

    test('nothing at all: one chapter named after the book', () async {
      final d = await _convert(
        buildMobi(html: '<body>${_body(6)}</body>', title: 'Flat Book'),
      );
      expect(d.tocSource, MobiTocSource.singleChapter);
      expect(_titles(d), ['Flat Book']);
      expect(d.chapters.single.blocks, hasLength(6));
      _expectGolden('single', d);
    });

    test('an empty text converts to no chapters', () async {
      final d = await _convert(buildMobi(html: '<html><body> </body></html>'));
      expect(d.chapters, isEmpty);
    });

    test('a boundary inside an open paragraph moves to its end', () async {
      final html =
          '<body><p>First part ends here and {{at:x}}keeps going.</p>'
          '<p>Second.</p>${_body(2)}</body>';
      final filled = withFilepos(html);
      final d = await _convert(
        buildMobi(
          html: filled,
          indxRecords: buildNcxIndex([
            (byteOffsetOf(filled, 'keeps going'), 'Middle', 0),
          ]),
        ),
      );
      expect(d.chapters, hasLength(2));
      expect(
        d.chapters.first.blocks.single.plainText,
        'First part ends here and keeps going.',
      );
      expect(d.chapters[1].title, 'Middle');
      expect(d.chapters[1].blocks.first.plainText, 'Second.');
    });
  });

  group('links and anchors', () {
    test('filepos links resolve across chapters to the right block', () async {
      // Multibyte letters before the target make byte and character offsets
      // differ.
      final html = withFilepos(
        '<body><h2>Één</h2><p>Naïve café — see <a filepos={{pos:note}}>the note</a>'
        ' and <a filepos={{pos:two}}>chapter two</a>.</p>'
        '<p><a filepos=0099999999>far away</a> and '
        '<a filepos=12x>bad</a></p>'
        '<mbp:pagebreak/>{{at:two}}<h2>Twee</h2><p>Smörgåsbord ünd more.</p>'
        '<p>Before the note.</p><p>{{at:note}}The note itself.</p>'
        '<p>After the note.</p></body>',
      );
      final d = await _convert(buildMobi(html: html));
      expect(_titles(d), ['Één', 'Twee']);
      final links = modelTargets(d.chapters.first.blocks).toList();
      expect(links, [
        InternalLinkTarget('c2', 'fp${byteOffsetOf(html, 'The note itself')}'),
        InternalLinkTarget('c2', 'fp${byteOffsetOf(html, '<h2>Twee')}'),
      ]);
      final two = d.chapters[1];
      final note = (links[0] as InternalLinkTarget).anchorId!;
      expect(
        two.blocks[two.blockOfAnchor(note)!].plainText,
        'The note itself.',
      );
      expect(two.blockOfAnchor((links[1] as InternalLinkTarget).anchorId!), 0);
      // Out-of-range and malformed filepos values are plain text.
      expect(d.chapters.first.blocks[2].plainText, 'far away and bad');
      _expectWellFormed(d);
    });

    test('a target in markup that converts to nothing moves on', () async {
      final html = withFilepos(
        '<body><p><a filepos={{pos:x}}>jump</a></p><mbp:pagebreak/>'
        '{{at:x}}<div> </div><mbp:pagebreak/><p>Landing.</p></body>',
      );
      final d = await _convert(buildMobi(html: html));
      final target = modelTargets(d.chapters.first.blocks).single;
      expect(target, isA<InternalLinkTarget>());
      final t = target as InternalLinkTarget;
      final c = d.chapters.firstWhere((x) => x.id == t.chapterId);
      expect(c.blocks[c.blockOfAnchor(t.anchorId!)!].plainText, 'Landing.');
    });

    test(
      'a name anchor becomes an anchor; external links stay external',
      () async {
        final d = await _convert(
          buildMobi(
            html:
                '<body><p><a name="top">Top</a> and <a href="#top">back</a> '
                'and <a href="https://example.org/x">out</a> and '
                '<a href="http://">empty</a>.</p></body>',
          ),
        );
        final blocks = d.chapters.single.blocks;
        expect(blocks.first.anchorIds, contains('top'));
        expect(modelTargets(blocks).toList(), [
          const InternalLinkTarget('c1', 'top'),
          const ExternalLinkTarget('https://example.org/x'),
        ]);
      },
    );
  });

  group('images', () {
    test('img recindex references the image records; others dropped', () async {
      final d = await _convert(
        buildMobi(
          html:
              '<body><h2>Pictures</h2><p>See:</p>'
              '<p><img recindex="00001" alt="A boat"/></p>'
              '<p><IMG RECINDEX=00002></p>'
              '<p><img recindex="00001"/></p>'
              '<p><img recindex="00009"/><img src="https://x.example/a.png"/>'
              '<img src="pic.jpg"/></p></body>',
          images: [
            pngBytes,
            jpegBytes,
            Uint8List.fromList([1, 2, 3]),
          ],
        ),
      );
      final imgs = [
        for (final b in modelBlocks(_all(d)))
          if (b is TextImageBlock) b,
      ];
      expect(
        [for (final i in imgs) i.path],
        ['img/mobi-00001.png', 'img/mobi-00002.jpg', 'img/mobi-00001.png'],
      );
      expect(imgs.first.altText, 'A boat');
      expect(
        [for (final r in d.images) (r.path, r.number, r.mediaType)],
        [
          ('img/mobi-00001.png', 0, 'image/png'),
          ('img/mobi-00002.jpg', 1, 'image/jpeg'),
        ],
      );
      expect(d.warnings.join(), contains('recindex 9'));
      _expectWellFormed(d);
    });
  });

  group('encodings', () {
    test('Windows-1252 punctuation and undefined bytes', () async {
      const html =
          '<body><p>“Quoted” — and ‘single’ … €5 caf\u00e9</p><p>X\u0081Y</p></body>';
      final bytes = <int>[
        for (final c in html.runes)
          switch (c) {
            0x201C => 0x93,
            0x201D => 0x94,
            0x2014 => 0x97,
            0x2018 => 0x91,
            0x2019 => 0x92,
            0x2026 => 0x85,
            0x20AC => 0x80,
            _ => c,
          },
      ];
      // buildMobi encodes with its own Latin-1 table: hand it Latin-1 text
      // whose bytes are the Windows-1252 ones.
      final d = await _convert(
        buildMobi(html: latin1.decode(bytes), encoding: 1252),
      );
      final text = _all(d).map((b) => b.plainText).toList();
      expect(text, ['“Quoted” — and ‘single’ … €5 café', 'X\uFFFDY']);
    });

    test('invalid UTF-8 becomes U+FFFD and entities decode', () async {
      final html = utf8.encode('<body><p>a');
      final rest = utf8.encode(
        'b &amp; &eacute; &#x263A; &bogus; & &#0; c</p></body>',
      );
      final file = buildMobi(
        html: latin1.decode([...html, 0xFF, 0xC3, ...rest]),
        encoding: 1252,
      );
      // Rewrite the header's encoding to UTF-8 (offset 28 of the MOBI
      // header, record 0 + 16).
      final at = recordOffset(file, 0) + 16 + 12;
      final utf = patched(file, (d) => d.setUint32(at, 65001));
      final d = await _convert(utf);
      expect(
        d.chapters.single.blocks.single.plainText,
        'a\uFFFD\uFFFDb & é ☺ &bogus; & \uFFFD c',
      );
    });
  });

  group('loose and hostile markup', () {
    test(
      'unclosed, upper-case and unquoted markup reads as HTML would',
      () async {
        final d = await _convert(
          buildMobi(
            html:
                '<HTML><BODY><P>One<P ALIGN=center>Two & three <B>bold<I>both'
                '</B> after<BLOCKQUOTE>Quoted<P>more</BLOCKQUOTE><UL><LI>a<LI>b'
                '</UL><TABLE><TR><TD>x<TD>y<TR><TD>z</TABLE>'
                '<p width="2em" height=1em>Indented</p><center>Centred</center>'
                '<font size=+1>Big <u>under</u></font><br>line'
                '<p>x < y and 1<2</p></BODY></HTML>',
          ),
        );
        final blocks = d.chapters.single.blocks;
        expect(blocks.map((b) => b.runtimeType.toString()).toList(), [
          'ParagraphBlock',
          'ParagraphBlock',
          'BlockQuoteBlock',
          'ListBlock',
          'TableBlock',
          'ParagraphBlock',
          'ParagraphBlock',
          'ParagraphBlock',
          'ParagraphBlock',
        ]);
        expect(blocks[1].plainText, 'Two & three boldboth after');
        expect((blocks[3] as ListBlock).items, hasLength(2));
        expect((blocks[4] as TableBlock).rows.map((r) => r.length), [2, 1]);
        expect(blocks[7].plainText, 'Big under\nline');
        expect(blocks[8].plainText, 'x < y and 1<2');
        final styles = [
          for (final s in modelSpans(blocks))
            if (s is StyledSpan) s.style,
        ];
        expect(styles, contains(TextSpanStyle.strong));
        expect(styles, contains(TextSpanStyle.emphasis));
      },
    );

    test('hostile markup leaves nothing executable or remote in the model', () async {
      const hostile = [
        '<script>EVIL_SCRIPT()</script>',
        '<SCRIPT type=text/javascript>if (a<b) EVIL_SCRIPT2()</SCRIPT>',
        '<style>p{background:url(EVIL_STYLE)}</style>',
        '<iframe src=https://EVIL_IFRAME.example/>EVIL_IFRAME_TEXT</iframe>',
        '<object data=EVIL.swf><param name=m value=EVIL_PARAM>EVIL_OBJ</object>',
        '<embed src=EVIL_EMBED.swf>',
        '<form action=https://EVIL_FORM.example/><input value=EVIL_INPUT>'
            '<textarea>EVIL_TEXTAREA</textarea></form>',
        '<p onclick=EVIL_ONCLICK() style="x:url(EVIL_STYLE_ATTR)">Visible</p>',
        '<a href=javascript:EVIL_JS()>js</a>',
        '<a href="data:text/html,EVIL_DATA">data</a>',
        '<a href=file:///EVIL_FILE>file</a>',
        '<a href=//EVIL_REL.example/>rel</a>',
        '<a filepos=javascript:EVIL_FP>fp</a>',
        '<img src=https://tracker.example/EVIL_PIXEL.gif alt=EVIL_ALT>',
        '<img recindex=00001 src=https://EVIL_SRC.example/>',
        '<img recindex=99999 alt=EVIL_MISSING>',
        '<meta http-equiv=refresh content="0;url=https://EVIL_META/">',
        '<base href=https://EVIL_BASE.example/>',
        '<!-- EVIL_COMMENT --><!DOCTYPE EVIL_DOCTYPE><?EVIL_PI?>',
        '<title>EVIL_TITLE</title>',
        '<svg><script>EVIL_SVG</script><foreignObject>EVIL_FO</foreignObject></svg>',
        '<a href="https://ok.example/" onmouseover=EVIL_HOVER>fine</a>',
        '<p title="<script>EVIL_ATTR_TAG</script>">Attr</p>',
      ];
      final b = StringBuffer(
        '<html><head><script>EVIL_HEAD</script></head><body>',
      );
      var n = 0;
      for (final h in hostile) {
        b.write('<p>Visible ${n++}</p><div>$h</div>');
      }
      b.write('</body></html>');
      final d = await _convert(
        buildMobi(html: b.toString(), images: [pngBytes]),
      );
      final blocks = _all(d);
      for (final s in modelStrings(blocks)) {
        expect(s, isNot(contains('EVIL')), reason: 'survived: "$s"');
      }
      for (final t in modelTargets(blocks)) {
        if (t is ExternalLinkTarget) {
          expect(t.url, 'https://ok.example/');
        }
      }
      for (final x in modelBlocks(blocks)) {
        if (x is TextImageBlock) {
          expect(TextImageBlock.isSafePath(x.path), isTrue);
        }
      }
      final text = blocks.map((b) => b.plainText).join('\n');
      for (var i = 0; i < hostile.length; i++) {
        expect(text, contains('Visible $i'));
      }
      _expectWellFormed(d);
    });

    test(
      'limits: deep nesting, a huge open paragraph, many page breaks',
      () async {
        final deep = '${'<div><b>' * 3000}Deep${'</b></div>' * 3000}';
        final huge = '<p>${'word ' * 300000}';
        final breaks = '<mbp:pagebreak/><p>x</p>' * 6000;
        for (final html in [deep, huge, breaks]) {
          final d = await _convert(buildMobi(html: '<body>$html</body>'));
          _expectWellFormed(d);
          expect(d.chapters.length, lessThanOrEqualTo(5000));
        }
      },
    );
  }, tags: 'security');

  group('variants', () {
    test('a KF8-only file has no MOBI 6 part; the KF8 path converts it '
        '(task 2.24)', () async {
      final file = buildMobi(html: '<p>x</p>', kf8Only: true);
      final r = await _result(file);
      expect(r, isA<MobiContentRefused>());
      final refused = r as MobiContentRefused;
      expect(refused.problem, MobiProblem.unsupportedVariant);
      expect(refused.reason, TextRefusal.mobiUnsupported);
      final c = (await MobiContainer.openBytes(file)) as MobiOk<MobiContainer>;
      final kf8 = await convertMobiContent(c.value);
      await c.value.close();
      expect(kf8, isA<MobiContentConverted>(), reason: '$kf8');
      expect(_all(kf8 as MobiContentConverted).single.plainText, 'x');
    });

    test('a combined file converts its MOBI 6 part', () async {
      final d = await _convert(
        buildMobi(
          html: '<body><h1>Six</h1>${_body(1)}</body>',
          kf8Html: '<html><body><p>KF8 text</p></body></html>',
        ),
      );
      expect(_all(d).first.plainText, 'Six');
      expect(d.warnings.join(), contains('MOBI 6 part'));
    });

    test('a bare PalmDOC book of plain text converts as TXT', () async {
      final b = StringBuffer();
      for (final n in ['I', 'II', 'III']) {
        b.write('CHAPTER $n.\n\n');
        for (var p = 0; p < 2; p++) {
          b.write(
            'The boats came in at dusk, one behind the other, and the '
            'harbour filled with voices and lamps.\n\n',
          );
        }
      }
      final d = await _convert(palmDocBook(b.toString()));
      expect(d.tocSource, MobiTocSource.plainText);
      expect(_titles(d), ['CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.']);
    });

    test('every compression gives the same chapters', () async {
      final html = _novel(guide: true);
      final expected = _chaptersJson(await _convert(buildMobi(html: html)));
      for (final c in [MobiCodes.none, MobiCodes.huffCdic]) {
        final d = await _convert(buildMobi(html: html, compression: c));
        expect(_chaptersJson(d), expected, reason: 'compression $c');
      }
    });

    test('the document carries the converter version and metadata', () async {
      final d = await _convert(
        buildMobi(html: _novel(), title: 'The Harbour Book', language: 'en'),
      );
      expect(d.document.converterVersion, mobiConverterVersion);
      expect(d.document.title, 'The Harbour Book');
      expect(d.document.language, 'en');
      expect(d.chapterRefs.map((r) => r.blockCount), [
        for (final c in d.chapters) c.blocks.length,
      ]);
    });
  });

  group('fuzzing', () {
    Uint8List mutate(Random r, List<int> source) {
      final b = List<int>.of(source);
      final edits = 1 + r.nextInt(8);
      const specials = [0x3C, 0x3E, 0x22, 0x27, 0x26, 0x2F, 0x3D, 0x20, 0x00];
      for (var e = 0; e < edits && b.isNotEmpty; e++) {
        final at = r.nextInt(b.length);
        switch (r.nextInt(5)) {
          case 0:
            b[at] = r.nextInt(256);
          case 1:
            b.insert(at, specials[r.nextInt(specials.length)]);
          case 2:
            b.removeRange(at, min(b.length, at + 1 + r.nextInt(40)));
          case 3:
            final end = min(b.length, at + 1 + r.nextInt(60));
            b.insertAll(r.nextInt(b.length), b.sublist(at, end));
          default:
            b[at] = specials[r.nextInt(specials.length)];
        }
      }
      return Uint8List.fromList(b);
    }

    test('mutated markup always gives a well-formed model', () async {
      final r = Random(208);
      final source = utf8.encode(_novel(guide: true));
      for (var i = 0; i < 150; i++) {
        final html = utf8.decode(mutate(r, source), allowMalformed: true);
        final result = await _result(
          buildMobi(
            html: html,
            compression: MobiCodes.none,
            images: [pngBytes],
          ),
        );
        expect(result, isA<MobiContentConverted>(), reason: 'case $i: $result');
        _expectWellFormed(result as MobiContentConverted);
      }
    });

    test('mutated INDX records never throw', () async {
      final r = Random(2008);
      final html = _novel();
      final index = buildNcxIndex([
        for (final n in ['Part One', 'Chapter 1.', 'Chapter 2.', 'Chapter 3.'])
          (byteOffsetOf(html, n), n, n.startsWith('Part') ? 0 : 1),
      ]);
      var ok = 0;
      for (var i = 0; i < 400; i++) {
        final which = r.nextInt(3);
        final recs = [
          for (var k = 0; k < 3; k++)
            k == which ? mutate(r, index[k]) : index[k],
        ];
        final parsed = parseMobiNcx(
          main: recs[0],
          dataRecords: [recs[1]],
          labelRecords: [recs[2]],
          encoding: MobiTextEncoding.utf8,
        );
        expect(
          parsed,
          anyOf(
            isA<MobiOk<List<MobiTocEntry>>>(),
            isA<MobiFailure<List<MobiTocEntry>>>(),
          ),
        );
        if (parsed is MobiOk) ok++;
        if (i % 40 == 0) {
          final d = await _convert(buildMobi(html: html, indxRecords: recs));
          _expectWellFormed(d);
        }
      }
      expect(ok, greaterThan(0));
    });

    test('mutated tokenizer input: tokens stay inside the text', () {
      final r = Random(28);
      final source = utf8.encode(_novel(guide: true));
      for (var i = 0; i < 300; i++) {
        final bytes = mutate(r, source);
        final tok = MobiMarkupTokenizer(bytes, MobiTextEncoding.utf8);
        final t = MobiToken();
        var last = 0;
        while (tok.next(t)) {
          expect(t.start, greaterThanOrEqualTo(last));
          expect(t.end, greaterThan(t.start));
          expect(t.end, lessThanOrEqualTo(bytes.length));
          last = t.end;
          if (t.kind == MobiTokenKind.text) tok.text(t);
        }
      }
    });
  });
}
