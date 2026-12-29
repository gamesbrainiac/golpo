// Block alignment, indent and spacing (add-companion-texts task 2.25): the
// mapping from CSS and legacy attributes to the model, inheritance,
// clamping, defaults for plain text and determinism.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/companion/epub/xhtml_converter.dart'
    show convertXhtmlTree;
import 'package:test/test.dart';

const _xmlns = 'xmlns="http://www.w3.org/1999/xhtml"';

XhtmlConversion _convert(
  String body, {
  String head = '',
  Map<String, String> sheets = const {},
}) => convertXhtml(
  '<html $_xmlns><head>$head</head><body>$body</body></html>',
  XhtmlDocumentContext(
    path: 'OEBPS/c1.xhtml',
    chapterId: 'c1',
    styles: CssBook(readSheet: (p) => sheets[p]),
  ),
);

List<BlockLayout> _layouts(String css, String body) => _convert(
  body,
  head: '<style>$css</style>',
).blocks.map((b) => b.layout).toList();

BlockLayout _one(String css, String body) => _layouts(css, body).single;

/// The MOBI 6 path: the tree built by the tokenizer, no style sheets.
List<TextBlock> _mobi(String markup) => convertXhtmlTree(
  parseXml('<html><body>$markup</body></html>'),
  XhtmlDocumentContext(path: 'text.html', chapterId: 'c1', styles: CssBook()),
).blocks;

void main() {
  group('property to field', () {
    test('text-align', () {
      expect(
        _one('p{text-align:center}', '<p>a</p>').alignment,
        BlockAlignment.center,
      );
      expect(
        _one('p{text-align:left}', '<p>a</p>').alignment,
        BlockAlignment.start,
      );
      expect(
        _one('p{text-align:right}', '<p>a</p>').alignment,
        BlockAlignment.end,
      );
      expect(
        _one('p{text-align:justify}', '<p>a</p>').alignment,
        BlockAlignment.justify,
      );
      expect(_one('p{color:red}', '<p>a</p>'), BlockLayout.none);
    });

    test('text-indent in 16 px steps, margins and spacing', () {
      final l = _one(
        'p{text-indent:2em;margin-left:32px;margin-right:1em;'
            'margin-top:16px;margin-bottom:8px}',
        '<p>a</p>',
      );
      expect(l.indentSteps, 2);
      expect(l.marginStartSteps, 2);
      expect(l.marginEndSteps, 1);
      expect(l.spacingBeforeSteps, 2);
      expect(l.spacingAfterSteps, 1);
      expect(l.alignment, isNull);
    });

    test('headings, preformatted, rules and quotes carry layout too', () {
      final blocks = _convert(
        '<h1>T</h1><pre>x</pre><hr/><blockquote><p>q</p></blockquote>',
        head:
            '<style>h1{text-align:center;margin-bottom:16px}'
            'pre,hr{margin-left:16px}'
            'blockquote{margin-left:32px;margin-top:8px}'
            'blockquote p{text-align:right}</style>',
      ).blocks;
      expect(blocks[0], isA<HeadingBlock>());
      expect(blocks[0].layout.alignment, BlockAlignment.center);
      expect(blocks[0].layout.spacingAfterSteps, 2);
      expect(blocks[1].layout.marginStartSteps, 1);
      expect(blocks[2].layout.marginStartSteps, 1);
      final q = blocks[3] as BlockQuoteBlock;
      expect(q.layout.marginStartSteps, 2);
      expect(q.layout.spacingBeforeSteps, 1);
      expect(q.layout.alignment, isNull);
      expect(q.blocks.single.layout.alignment, BlockAlignment.end);
    });

    test('a linked style sheet, a style element and an inline style', () {
      final linked = _convert(
        '<p>a</p>',
        head: '<link rel="stylesheet" type="text/css" href="s.css"/>',
        sheets: {'OEBPS/s.css': 'p{text-align:center}'},
      );
      expect(linked.blocks.single.layout.alignment, BlockAlignment.center);
      final inline = _convert('<p style="text-indent:16px">a</p>');
      expect(inline.blocks.single.layout.indentSteps, 1);
      expect(
        _one('.c{text-align:right}', '<p class="c">a</p>').alignment,
        BlockAlignment.end,
      );
    });

    test('an image takes the alignment of its paragraph', () {
      final r = convertXhtml(
        '<html $_xmlns><head><style>p{text-align:center}</style></head>'
        '<body><p><img src="a.png" alt="pic"/></p></body></html>',
        XhtmlDocumentContext(
          path: 'OEBPS/c1.xhtml',
          chapterId: 'c1',
          styles: CssBook(),
          imageOfPath: const {'OEBPS/a.png': 'img/a.png'},
        ),
      );
      final img = r.blocks.whereType<TextImageBlock>().single;
      expect(img.layout.alignment, BlockAlignment.center);
      expect(img.layout.indentSteps, 0);
    });
  });

  group('inheritance', () {
    test('text-align and text-indent inherit, margins and spacing do not', () {
      final l = _layouts(
        '.d{text-align:center;text-indent:16px;margin-left:16px;'
            'margin-top:16px}',
        '<div class="d"><p>a</p></div>',
      ).single;
      expect(l.alignment, BlockAlignment.center);
      expect(l.indentSteps, 1);
      expect(l.spacingBeforeSteps, 0);
      // The container's side margin insets what it holds.
      expect(l.marginStartSteps, 1);
    });

    test('a child may override and nested insets add up', () {
      final l = _layouts(
        '.a{margin-left:16px;text-align:center}.b{margin-left:16px}'
            'p{text-align:left}',
        '<div class="a"><div class="b"><p>x</p></div></div>',
      ).single;
      expect(l.marginStartSteps, 2);
      expect(l.alignment, BlockAlignment.start);
    });

    test('text directly in a container uses the container style once', () {
      final blocks = _convert(
        'before<p>mid</p>after',
        head: '<style>body{text-align:right;margin-left:16px}</style>',
      ).blocks;
      expect(blocks.map((b) => b.layout.marginStartSteps), [1, 1, 1]);
      expect(blocks.map((b) => b.layout.alignment).toSet(), {
        BlockAlignment.end,
      });
    });
  });

  group('legacy attributes', () {
    test('center and align', () {
      final blocks = _convert(
        '<center><p>a</p></center><p align="right">b</p>'
        '<h2 align="center">c</h2><div align="justify"><p>d</p></div>',
      ).blocks;
      expect(blocks.map((b) => b.layout.alignment), [
        BlockAlignment.center,
        BlockAlignment.end,
        BlockAlignment.center,
        BlockAlignment.justify,
      ]);
    });

    test('a style rule wins over the attribute', () {
      expect(
        _one('p{text-align:left}', '<p align="center">a</p>').alignment,
        BlockAlignment.start,
      );
    });

    test('MOBI 6: center, align and p width and height', () {
      final blocks = _mobi(
        '<center>Title</center><p width="2em" height="1em">Indented</p>'
        '<p align="right" width="12" height="20">Right</p><p>Plain</p>',
      );
      expect(blocks[0].layout.alignment, BlockAlignment.center);
      expect(blocks[1].layout.indentSteps, 2);
      expect(blocks[1].layout.spacingBeforeSteps, 2);
      expect(blocks[2].layout.alignment, BlockAlignment.end);
      expect(blocks[2].layout.indentSteps, 1);
      expect(blocks[2].layout.spacingBeforeSteps, 3);
      expect(blocks[3].layout, BlockLayout.none);
    });

    test('MOBI 6: inline style attributes apply', () {
      final b = _mobi('<p style="text-align:center;margin-left:16px">x</p>');
      expect(b.single.layout.alignment, BlockAlignment.center);
      expect(b.single.layout.marginStartSteps, 1);
    });

    test('hostile attribute values are ignored or clamped', () {
      final blocks = _mobi(
        '<p width="99999em" height="-4">a</p><p width="abc" height="1e99">b'
        '</p><p width="" align="bogus">c</p>',
      );
      expect(blocks[0].layout.indentSteps, BlockLayout.maxIndentSteps);
      expect(blocks[0].layout.spacingBeforeSteps, 0);
      expect(blocks[1].layout, BlockLayout.none);
      expect(blocks[2].layout, BlockLayout.none);
    }, tags: 'security');
  });

  group('clamping', () {
    test('huge and negative lengths cannot leave the caps', () {
      final l = _one(
        'p{text-indent:100000px;margin-left:1000000px;margin-right:9999em;'
            'margin-top:99999px;margin-bottom:-50px}',
        '<p>a</p>',
      );
      expect(l.indentSteps, BlockLayout.maxIndentSteps);
      expect(l.marginStartSteps, BlockLayout.maxIndentSteps);
      expect(l.marginEndSteps, BlockLayout.maxIndentSteps);
      expect(l.spacingBeforeSteps, BlockLayout.maxSpacingSteps);
      expect(l.spacingAfterSteps, 0);
    });

    test('deeply nested insets stop at the cap', () {
      final l = _layouts(
        'div{margin-left:64px}',
        '${'<div>' * 12}<p>x</p>${'</div>' * 12}',
      ).single;
      expect(l.marginStartSteps, BlockLayout.maxIndentSteps);
    });
  });

  group('poetry', () {
    test(
      'short lines with no spacing and stepped indents keep their shape',
      () {
        const css =
            'p{margin:0}p.i1{margin-left:16px}p.i2{margin-left:32px}'
            'p.h{margin-left:32px;text-indent:-32px}'
            'p.last{margin-bottom:16px}';
        final blocks = _convert(
          '<p>Tyger Tyger, burning bright,</p>'
          '<p class="i1">In the forests of the night;</p>'
          '<p class="i2">What immortal hand or eye</p>'
          '<p class="h">Could frame thy fearful<br/>symmetry?</p>'
          '<p class="last">End.</p>',
          head: '<style>$css</style>',
        ).blocks;
        expect(blocks.map((b) => b.layout.marginStartSteps), [0, 1, 2, 2, 0]);
        expect(blocks.map((b) => b.layout.spacingBeforeSteps), everyElement(0));
        expect(blocks.map((b) => b.layout.spacingAfterSteps), [0, 0, 0, 0, 2]);
        // A hanging indent has no first-line outdent in the model: the lines
        // keep their inset and nothing is negative.
        expect(blocks[3].layout.indentSteps, 0);
        expect(blocks.length, 5);
      },
    );
  });

  group('plain text and determinism', () {
    test('TXT blocks use the reader defaults', () {
      final d = convertTxt('First paragraph.\n\nSecond one.\n');
      for (final c in d.chapters) {
        for (final b in c.blocks) {
          expect(b.layout, BlockLayout.none);
        }
      }
    });

    test('the same input gives the same layouts', () {
      String run() => _layouts(
        'p{text-align:center;text-indent:1em;margin-top:8px}',
        '<p>a</p><div align="right"><p>b</p></div>',
      ).join();
      expect(run(), run());
    });
  });
}
