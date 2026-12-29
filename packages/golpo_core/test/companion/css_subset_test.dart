// The CSS subset (add-companion-texts task 2.23; design D4; spec "EPUB
// rendering": "Unsupported CSS SHALL be ignored without error"): the parser,
// the cascade and its use by the XHTML converter.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/companion/epub/xhtml_converter.dart'
    show convertXhtmlTree;
import 'package:test/test.dart';

import '../support/epub_convert_support.dart';
import '../support/model_walk.dart';

const _xmlns = 'xmlns="http://www.w3.org/1999/xhtml"';

XhtmlConversion _convert(
  String body, {
  Map<String, String> sheets = const {},
  String head = '',
  CssBook? book,
  String path = 'OEBPS/c1.xhtml',
}) {
  final styles = book ?? CssBook(readSheet: (p) => sheets[p]);
  return convertXhtml(
    '<html $_xmlns><head>$head</head><body>$body</body></html>',
    XhtmlDocumentContext(path: path, chapterId: 'c1', styles: styles),
  );
}

/// Converts with one `<style>` sheet.
XhtmlConversion _styled(String css, String body) =>
    _convert(body, head: '<style>$css</style>');

CssStyle _style(
  String css,
  CssElement el, {
  List<CssElement> ancestors = const [],
  CssStyle parent = CssStyle.initial,
  String? inline,
}) =>
    CssStyleIndex.parse(css)
        .resolve(el, ancestors, parent, inlineStyle: inline);

const _p = CssElement('p');

String _text(XhtmlConversion r) => r.blocks.map((b) => b.plainText).join('|');

List<TextSpanNode> _spans(XhtmlConversion r, [int block = 0]) =>
    (r.blocks[block] as ParagraphBlock).spans;

void main() {
  group('property mapping (cascade level)', () {
    test('font-style', () {
      expect(_style('p{font-style:italic}', _p).italic, isTrue);
      expect(_style('p{font-style:oblique}', _p).italic, isTrue);
      expect(_style('p{font-style:oblique 10deg}', _p).italic, isTrue);
      expect(_style('p{font-style:normal}', _p).italic, isFalse);
      expect(_style('p{font-style:bogus}', _p).italic, isFalse);
    });

    test('font-weight', () {
      expect(_style('p{font-weight:bold}', _p).bold, isTrue);
      expect(_style('p{font-weight:700}', _p).bold, isTrue);
      expect(_style('p{font-weight:600}', _p).bold, isTrue);
      expect(_style('p{font-weight:500}', _p).bold, isFalse);
      expect(_style('p{font-weight:normal}', _p).bold, isFalse);
      expect(_style('p{font-weight:lighter}', _p).bold, isFalse);
    });

    test('text-align', () {
      for (final (v, a) in [
        ('left', CssAlign.left),
        ('right', CssAlign.right),
        ('center', CssAlign.center),
        ('justify', CssAlign.justify),
        ('start', CssAlign.left),
        ('end', CssAlign.right),
      ]) {
        expect(_style('p{text-align:$v}', _p).align, a, reason: v);
      }
      expect(_style('p{text-align:match-parent}', _p).align, isNull);
    });

    test('text-indent quantised and clamped', () {
      expect(_style('p{text-indent:1em}', _p).indentSteps, 1);
      expect(_style('p{text-indent:2em}', _p).indentSteps, 2);
      expect(_style('p{text-indent:32px}', _p).indentSteps, 2);
      expect(_style('p{text-indent:24pt}', _p).indentSteps, 2);
      expect(_style('p{text-indent:1rem}', _p).indentSteps, 1);
      expect(_style('p{text-indent:50%}', _p).indentSteps, 8); // clamped
      expect(_style('p{text-indent:-3em}', _p).indentSteps, 0);
      expect(_style('p{text-indent:99999em}', _p).indentSteps, 8);
      expect(_style('p{text-indent:0}', _p).indentSteps, 0);
      expect(_style('p{text-indent:3}', _p).indentSteps, 0); // unitless
    });

    test('margins, longhand and shorthand', () {
      final s = _style('p{margin-left:2em;margin-right:1em}', _p);
      expect((s.marginLeftSteps, s.marginRightSteps), (2, 1));
      final all = _style('p{margin:1em 2em 3em 4em}', _p);
      expect(all.spaceBeforeSteps, 2);
      expect(all.marginRightSteps, 2);
      expect(all.spaceAfterSteps, 4); // clamped
      expect(all.marginLeftSteps, 4);
      final two = _style('p{margin:0 3em}', _p);
      expect((two.marginLeftSteps, two.marginRightSteps), (3, 3));
      expect(_style('p{margin:auto}', _p).marginLeftSteps, 0);
      expect(_style('p{margin:1em 2em 3em 4em 5em}', _p).marginLeftSteps, 0);
      expect(_style('p{margin-left:-5em}', _p).marginLeftSteps, 0);
      expect(_style('p{margin-top:1em}', _p).spaceBeforeSteps, 2);
      expect(_style('p{margin-bottom:0.5em}', _p).spaceAfterSteps, 1);
    });

    test('vertical-align', () {
      expect(
        _style('p{vertical-align:sub}', _p).vertical,
        CssVerticalAlign.sub,
      );
      expect(
        _style('p{vertical-align:super}', _p).vertical,
        CssVerticalAlign.superscript,
      );
      expect(
        _style('p{vertical-align:top}', _p).vertical,
        CssVerticalAlign.baseline,
      );
    });

    test('display and visibility', () {
      expect(_style('p{display:none}', _p).hidden, isTrue);
      expect(_style('p{display:none;display:block}', _p).hidden, isFalse);
      expect(_style('p{visibility:hidden}', _p).invisible, isTrue);
      expect(_style('p{visibility:collapse}', _p).invisible, isTrue);
      expect(_style('p{visibility:visible}', _p).invisible, isFalse);
    });

    test('lengths: units, absurd and malformed values', () {
      expect(_style('p{margin-left:1e9em}', _p).marginLeftSteps, 0);
      expect(_style('p{margin-left:calc(1em + 2px)}', _p).marginLeftSteps, 0);
      expect(
        _style('p{margin-left:9999999999999999999px}', _p).marginLeftSteps,
        8,
      );
      expect(_style('p{margin-left:2furlongs}', _p).marginLeftSteps, 0);
      expect(_style('p{margin-left:}', _p).marginLeftSteps, 0);
    });
  });

  group('everything else is ignored', () {
    test('floats, positioning, colours and the rest change nothing', () {
      const css =
          'p{float:left;position:absolute;top:0;left:0;width:10em;'
          'background:url(http://evil/x.png);color:red;font-family:Evil;'
          'font-size:3em;content:"x";behavior:url(x.htc);'
          '-moz-binding:url(x);width:expression(alert(1));z-index:9;'
          'line-height:9;padding:1em}';
      expect(_style(css, _p), CssStyle.initial);
    });

    test('url() and expression() never make a declaration count', () {
      expect(_style('p{margin-left:url(http://x/a)}', _p).marginLeftSteps, 0);
      expect(_style(r'p{font-style:\69talic}', _p).italic, isFalse);
      expect(_style('p{font-style:"italic"}', _p).italic, isFalse);
      expect(_style('p{font-style:var(--x)}', _p).italic, isFalse);
    });

    test(
      'floats and absolute positioning leave the block in reading order',
      () {
        final r = _styled(
          '.f{float:left;width:50%} .a{position:absolute;top:0}',
          '<p class="f">First</p><p class="a">Second</p><p>Third</p>',
        );
        expect(r.blocks.map((b) => b.plainText), ['First', 'Second', 'Third']);
        expect(r.blocks.every((b) => b is ParagraphBlock), isTrue);
        expect(r.warnings, isEmpty);
      },
    );
  });

  group('selectors and the cascade', () {
    test('type, class, id, compound, descendant, child, list, universal', () {
      const div = CssElement('div', null, ['box']);
      const span = CssElement('span', 'x', ['a', 'b']);
      expect(_style('span{font-style:italic}', span).italic, isTrue);
      expect(_style('.a{font-style:italic}', span).italic, isTrue);
      expect(_style('.b.a{font-style:italic}', span).italic, isTrue);
      expect(_style('.c{font-style:italic}', span).italic, isFalse);
      expect(_style('#x{font-style:italic}', span).italic, isTrue);
      expect(_style('span#x.a{font-style:italic}', span).italic, isTrue);
      expect(
        _style('div span{font-style:italic}', span, ancestors: [div]).italic,
        isTrue,
      );
      expect(
        _style('div>span{font-style:italic}', span, ancestors: [div]).italic,
        isTrue,
      );
      expect(
        _style('.box > span{font-style:italic}', span, ancestors: [div]).italic,
        isTrue,
      );
      const mid = CssElement('p');
      expect(
        _style(
          'div>span{font-style:italic}',
          span,
          ancestors: [div, mid],
        ).italic,
        isFalse,
      );
      expect(
        _style(
          'div span{font-style:italic}',
          span,
          ancestors: [div, mid],
        ).italic,
        isTrue,
      );
      expect(_style('h1,span{font-style:italic}', span).italic, isTrue);
      expect(_style('*{font-style:italic}', span).italic, isTrue);
      expect(_style('SPAN{font-style:italic}', span).italic, isTrue);
    });

    test('a rule with an unsupported selector is ignored whole', () {
      const el = CssElement('p', 'a', ['b']);
      for (final sel in [
        'p[class]',
        'p:first-child',
        'p::first-line',
        'p + p',
        'p ~ p',
        'p, p:hover',
        'ns|p',
        '.',
        '#',
        'p..b',
        '>p',
        'p >',
        'p@x',
      ]) {
        expect(
          _style('$sel{font-style:italic}', el).italic,
          isFalse,
          reason: sel,
        );
      }
    });

    test('specificity beats source order; later wins on a tie', () {
      const el = CssElement('p', 'i', ['c']);
      expect(
        _style('#i{font-style:normal} .c{font-style:italic}', el).italic,
        isFalse,
      );
      expect(
        _style('.c{font-style:italic} p{font-style:normal}', el).italic,
        isTrue,
      );
      expect(
        _style('p{font-style:italic} p{font-style:normal}', el).italic,
        isFalse,
      );
    });

    test('!important beats specificity and inline, normally', () {
      const el = CssElement('p', 'i');
      expect(
        _style(
          'p{font-style:italic!important} #i{font-style:normal}',
          el,
        ).italic,
        isTrue,
      );
      expect(
        _style(
          'p{font-weight:bold !important}',
          el,
          inline: 'font-weight:normal',
        ).bold,
        isTrue,
      );
      expect(
        _style('#i{font-weight:normal}', el, inline: 'font-weight:bold').bold,
        isTrue,
      );
      expect(
        _style(
          'p{font-weight:bold!important}',
          el,
          inline: 'font-weight:normal!important',
        ).bold,
        isFalse,
      );
    });

    test('inheritance: inherited properties only', () {
      const parent = CssStyle(
        italic: true,
        bold: true,
        align: CssAlign.center,
        indentSteps: 2,
        marginLeftSteps: 3,
        spaceAfterSteps: 2,
        vertical: CssVerticalAlign.sub,
        invisible: true,
      );
      final child = _style('p{color:red}', _p, parent: parent);
      expect(child.italic, isTrue);
      expect(child.bold, isTrue);
      expect(child.align, CssAlign.center);
      expect(child.indentSteps, 2);
      expect(child.invisible, isTrue);
      expect(child.marginLeftSteps, 0);
      expect(child.spaceAfterSteps, 0);
      expect(child.vertical, CssVerticalAlign.baseline);
      final matched = _style(
        'p{font-style:normal;visibility:visible}',
        _p,
        parent: parent,
      );
      expect(matched.italic, isFalse);
      expect(matched.invisible, isFalse);
      expect(matched.bold, isTrue);
    });

    test('many rules and elements stay cheap', () {
      final css = StringBuffer();
      for (var i = 0; i < 5000; i++) {
        css.write('.c$i{font-style:italic}');
      }
      final index = CssStyleIndex.parse(css.toString())..beginChapter();
      for (var n = 0; n < 5000; n++) {
        index.resolve(
          CssElement('p', null, ['c${n % 7000}']),
          const [],
          CssStyle.initial,
        );
      }
      expect(index.exhausted, isFalse);
    });
  });

  group('parsing is tolerant', () {
    test('comments, escapes, at-rules and junk between rules', () {
      const css =
          '/* c */ @charset "utf-8"; @namespace x url(http://x/);\n'
          '@font-face{font-family:F;src:url(http://evil/f.woff)}\n'
          '@page{margin:1in} @keyframes k{from{margin-left:9em}}\n'
          '@unknown thing;\n'
          'p /* mid */ { font-style /* c */ : italic ; /* x */ }\n'
          '}} ;; <!-- --> .z{font-weight:bold}\n'
          'em{font-style:italic';
      const el = CssElement('p', null, ['z']);
      final s = _style(css, el);
      expect(s.italic, isTrue);
      expect(s.bold, isTrue);
      // A block left open at the end of the sheet is closed there.
      expect(_style(css, const CssElement('em')).italic, isTrue);
    });

    test('a bad rule does not stop the next one', () {
      const css = 'p{ ;; } x:y; q ; .a{font-style:italic} .b{font-weight:bold}';
      final s = _style(css, const CssElement('p', null, ['a', 'b']));
      expect(s.italic, isTrue);
    });

    test('hostile input never throws', () {
      for (final css in [
        '',
        '{',
        '}',
        '@',
        '@media',
        '@media screen{',
        '@import',
        '"',
        "'",
        'p{"}',
        'p{font-style:"italic}',
        '/*',
        'p{/*',
        'p\\',
        'p{a:b\\',
        '\\',
        '(((((',
        '@media screen{@media screen{@media screen{@media screen{'
            '@media screen{@media screen{p{font-style:italic}}}}}}}',
        '{' * 100000,
        'p{' * 50000,
        'a{b:c;' * 100000,
        '${'a,' * 100000}b{font-style:italic}',
        'p{font-style:italic;}' * 100000,
        String.fromCharCodes([0, 1, 2, 0xD800, 0xFFFF, 0x7F]),
      ]) {
        expect(() => CssStyleIndex.parse(css), returnsNormally);
        final index = CssStyleIndex.parse(css)..beginChapter();
        expect(
          () => index.resolve(_p, const [], CssStyle.initial),
          returnsNormally,
        );
      }
    }, tags: 'security');
  });

  group('@media', () {
    test('all and screen apply; print and conditions are skipped', () {
      const css =
          '@media print{p{font-style:italic}} '
          '@media screen and (min-width:100px){p{font-weight:bold}} '
          '@media screen{p{text-align:center}} '
          '@media all{p{text-indent:2em}} '
          '@media only screen{p{margin-left:2em}} '
          '@media print, screen{p{margin-right:2em}}';
      final s = _style(css, _p);
      expect(s.italic, isFalse);
      expect(s.bold, isFalse);
      expect(s.align, CssAlign.center);
      expect(s.indentSteps, 2);
      expect(s.marginLeftSteps, 2);
      expect(s.marginRightSteps, 2);
    });
  });

  group('the converter', () {
    test('font-style and font-weight become emphasis and strong', () {
      final r = _styled(
        '.i{font-style:italic} .b{font-weight:bold}',
        '<p>A <span class="i">slanted</span> and <span class="b">heavy</span>'
            ' and <span class="i b">both</span>.</p>',
      );
      final spans = _spans(r);
      expect(
        spans[1],
        const StyledSpan(TextSpanStyle.emphasis, [TextRun('slanted')]),
      );
      expect(
        spans[3],
        const StyledSpan(TextSpanStyle.strong, [TextRun('heavy')]),
      );
      expect(spans[5], isA<StyledSpan>());
      expect(spans[5].plainText, 'both');
      expect(_text(r), 'A slanted and heavy and both.');
    });

    test('a style on a block is inherited by its text, once', () {
      final r = _styled(
        'div{font-style:italic} em{font-style:italic}',
        '<div><p>one <em>two</em></p></div>',
      );
      final spans = _spans(r);
      expect(spans.length, 1);
      final outer = spans.single as StyledSpan;
      expect(outer.style, TextSpanStyle.emphasis);
      expect(outer.children.whereType<StyledSpan>(), isEmpty);
    });

    test('vertical-align sub and super become sub and sup', () {
      final r = _styled(
        '.s{vertical-align:sub} .u{vertical-align:super}',
        '<p>H<span class="s">2</span>O x<span class="u">2</span></p>',
      );
      final styles = _spans(r).whereType<StyledSpan>().map((s) => s.style);
      expect(styles, [TextSpanStyle.subscript, TextSpanStyle.superscript]);
    });

    test('display:none omits the element, its ids and its text', () {
      final r = _styled(
        '.h{display:none} #g{display:none}',
        '<p>Seen</p><div class="h"><p id="a">HIDDEN-A</p></div>'
            '<p id="g">HIDDEN-B</p><p>Also <span class="h">HIDDEN-C</span>seen'
            '</p><ul><li class="h">HIDDEN-D</li><li>kept</li></ul>'
            '<table><tr class="h"><td>HIDDEN-E</td></tr>'
            '<tr><td class="h">HIDDEN-F</td><td>cell</td></tr></table>'
            '<dl><dt class="h">HIDDEN-G</dt><dd>def</dd></dl>'
            '<pre>x<span class="h">HIDDEN-H</span>y</pre>',
      );
      final all = modelStrings(r.blocks).join('|');
      expect(all, isNot(contains('HIDDEN')));
      expect(all, contains('Seen'));
      expect(all, contains('Also seen'));
      expect(all, contains('kept'));
      expect(all, contains('cell'));
      expect(all, contains('def'));
      expect(all, contains('xy'));
      expect(r.blocks.map((b) => b.anchorIds).expand((a) => a), isEmpty);
    });

    test('a display:none body or html leaves nothing', () {
      expect(_styled('body{display:none}', '<p>HIDDEN</p>').blocks, isEmpty);
      expect(_styled('html{display:none}', '<p>HIDDEN</p>').blocks, isEmpty);
    });

    test('an inline style hides too, and display:block shows again', () {
      final r = _convert(
        '<p style="display:none">HIDDEN</p><p style="display:block">shown</p>',
        head: '<style>p{display:none}</style>',
      );
      expect(_text(r), 'shown');
    });

    test('visibility:hidden omits own text but not a visible descendant', () {
      final r = _styled(
        '.v{visibility:hidden} .s{visibility:visible}',
        '<p>a <span class="v">HIDDEN <b class="s">shown</b> HIDDEN2</span>'
            ' z</p><p class="v">HIDDEN3<img src="x.png" alt="HIDDEN4"/></p>',
      );
      final all = modelStrings(r.blocks).join('|');
      expect(all, isNot(contains('HIDDEN')));
      expect(_text(r), contains('shown'));
      expect(r.blocks.length, 1);
    });

    test('alignment, indentation and margins reach the block layout; the '
        'text is the same', () {
      final plain = _convert('<p>Text</p>');
      final styled = _styled(
        'p{text-align:center;text-indent:2em;margin-left:3em;margin-top:1em}',
        '<p>Text</p>',
      );
      expect(styled.blocks.single.plainText, plain.blocks.single.plainText);
      expect(
        styled.blocks.single.layout,
        BlockLayout(
          alignment: BlockAlignment.center,
          indentSteps: 2,
          marginStartSteps: 3,
          spacingBeforeSteps: 2,
        ),
      );
    });

    test('linked local style sheets, resolved against the document', () {
      final r = _convert(
        '<p class="i">x</p>',
        sheets: {'OEBPS/css/s.css': '.i{font-style:italic}'},
        head: '<link rel="stylesheet" type="text/css" href="css/s.css"/>',
      );
      expect(_spans(r).single, isA<StyledSpan>());
    });

    test('remote, missing, alternate and non-CSS links are ignored', () {
      final r = _convert(
        '<p class="i">x</p>',
        sheets: {'OEBPS/ok.css': '.i{font-style:italic}'},
        head:
            '<link rel="stylesheet" href="https://evil.example/a.css"/>'
            '<link rel="stylesheet" href="//evil.example/a.css"/>'
            '<link rel="stylesheet" href="missing.css"/>'
            '<link rel="alternate stylesheet" href="ok.css"/>'
            '<link rel="stylesheet" type="text/x-other" href="ok.css"/>'
            '<link rel="icon" href="ok.css"/>'
            '<link rel="stylesheet" media="print" href="ok.css"/>',
      );
      expect(_spans(r).single, isA<TextRun>());
    });

    test('@import follows local sheets to a bounded depth', () {
      final sheets = {
        'OEBPS/a.css': '@import "b.css"; .a{font-weight:bold}',
        'OEBPS/b.css': "@import url('c.css'); .b{font-style:italic}",
        'OEBPS/c.css': '@import "d.css"; .c{vertical-align:super}',
        'OEBPS/d.css': '@import "e.css"; .d{font-weight:bold}',
        'OEBPS/e.css': '.e{font-weight:bold}',
      };
      final r = _convert(
        '<p><span class="a">A</span><span class="b">B</span>'
        '<span class="c">C</span><span class="d">D</span>'
        '<span class="e">E</span></p>',
        sheets: sheets,
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      final spans = _spans(r);
      expect(spans.map((s) => s is StyledSpan ? s.style : null), [
        TextSpanStyle.strong,
        TextSpanStyle.emphasis,
        TextSpanStyle.superscript,
        TextSpanStyle.strong, // depth 3: d.css is the last followed
        null, // e.css is too deep
      ]);
    });

    test('@import cycles and remote imports are harmless', () {
      final r = _convert(
        '<p class="a">A</p>',
        sheets: {
          'OEBPS/a.css':
              '@import "b.css"; @import "https://evil.example/x.css"; '
              '@import url(//evil.example/y.css); .a{font-style:italic}',
          'OEBPS/b.css': '@import "a.css";',
        },
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      expect(_spans(r).single, isA<StyledSpan>());
    });

    test('an @import after a rule is ignored', () {
      final r = _convert(
        '<p class="a">A</p>',
        sheets: {
          'OEBPS/a.css': '.x{margin:0} @import "b.css";',
          'OEBPS/b.css': '.a{font-style:italic}',
        },
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      expect(_spans(r).single, isA<TextRun>());
    });

    test('style sources apply in document order', () {
      final r = _convert(
        '<p class="a">A</p>',
        sheets: {'OEBPS/a.css': '.a{font-style:italic}'},
        head:
            '<link rel="stylesheet" href="a.css"/>'
            '<style>.a{font-style:normal}</style>',
      );
      expect(_spans(r).single, isA<TextRun>());
    });

    test('inline vs linked vs style attribute', () {
      final r = _convert(
        '<p class="a" style="font-weight:bold">A</p>',
        sheets: {'OEBPS/a.css': '.a{font-weight:normal;font-style:italic}'},
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      final outer = _spans(r).single as StyledSpan;
      expect(
        {outer.style, (outer.children.single as StyledSpan).style},
        {TextSpanStyle.strong, TextSpanStyle.emphasis},
      );
    });

    test('without a style context nothing is styled', () {
      final r = convertXhtml(
        '<html $_xmlns><head><style>p{font-style:italic}</style></head>'
        '<body><p style="font-weight:bold">x</p><p style="display:none">'
        'y</p></body></html>',
        const XhtmlDocumentContext(path: 'a.xhtml', chapterId: 'c1'),
      );
      expect(r.blocks.map((b) => b.plainText), ['x', 'y']);
      expect(_spans(r).single, isA<TextRun>());
    });

    test('convertXhtmlTree honours style attributes (MOBI)', () {
      final root = parseXml(
        '<html><body><p style="font-style:italic">x</p>'
        '<p style="display:none">HIDDEN</p></body></html>',
      );
      final r = convertXhtmlTree(
        root,
        XhtmlDocumentContext(
          path: 'text.html',
          chapterId: 'c1',
          styles: CssBook(),
        ),
      );
      expect(r.blocks.map((b) => b.plainText), ['x']);
      expect(_spans(r).single, isA<StyledSpan>());
    });

    test('deterministic: the same input gives the same model', () {
      String run() => _styled(
        '.i{font-style:italic} p{text-align:center} .h{display:none}',
        '<p class="i">a</p><p class="h">b</p><p>c <em>d</em></p>',
      ).blocks.map((b) => b.toString()).join();
      expect(run(), run());
    });
  });

  group('limits', () {
    test('a style sheet over the size limit is ignored with a warning', () {
      final big = '.a{font-style:italic}${' ' * (1024 * 1024)}';
      final book = CssBook(readSheet: (_) => big);
      final r = _convert(
        '<p class="a">A</p>',
        book: book,
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      expect(_spans(r).single, isA<TextRun>());
      expect(book.warnings.single, contains('size limit'));
    });

    test('a 5 MiB style sheet costs nothing and styles nothing', () {
      final sheet = '.a{font-style:italic}' * (5 * 1024 * 1024 ~/ 21);
      final book = CssBook(readSheet: (_) => sheet);
      final r = _convert(
        '<p class="a">A</p>',
        book: book,
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      expect(_spans(r).single, isA<TextRun>());
    });

    test('total CSS per book is bounded', () {
      final sheet = '.a{font-style:italic}${' ' * (900 * 1024)}';
      final book = CssBook(readSheet: (p) => '$sheet/*$p*/');
      var styled = 0;
      for (var i = 0; i < 8; i++) {
        final r = _convert(
          '<p class="a">A</p>',
          book: book,
          head: '<link rel="stylesheet" href="s$i.css"/>',
        );
        if (_spans(r).single is StyledSpan) styled++;
      }
      expect(styled, 4); // 4 MiB budget, 0.9 MiB each
      expect(book.warnings, isNotEmpty);
    });

    test('the rule count is bounded', () {
      final sheet = StringBuffer();
      for (var i = 0; i < CompanionTextLimits.maxCssRulesPerBook + 100; i++) {
        sheet.write('.c$i{font-style:italic}');
      }
      final book = CssBook(readSheet: (_) => sheet.toString());
      final r = _convert(
        '<p class="c0">A</p><p class="c${CompanionTextLimits.maxCssRulesPerBook + 50}">B</p>',
        book: book,
        head: '<link rel="stylesheet" href="a.css"/>',
      );
      expect(r.blocks[0], isA<ParagraphBlock>());
      expect((r.blocks[0] as ParagraphBlock).spans.single, isA<StyledSpan>());
      expect((r.blocks[1] as ParagraphBlock).spans.single, isA<TextRun>());
      expect(book.warnings.any((w) => w.contains('too many rules')), isTrue);
    });

    test('selector lists and complexity are bounded', () {
      final many = List.filled(33, 'p').join(',');
      expect(_style('$many{font-style:italic}', _p).italic, isFalse);
      final long = List.filled(9, 'p').join(' ');
      expect(
        _style(
          '$long{font-style:italic}',
          _p,
          ancestors: List.filled(10, _p),
        ).italic,
        isFalse,
      );
      final ok = List.filled(8, 'p').join(' ');
      expect(
        _style(
          '$ok{font-style:italic}',
          _p,
          ancestors: List.filled(10, _p),
        ).italic,
        isTrue,
      );
    });

    test('declarations per rule are bounded', () {
      final decls = [
        for (var i = 0; i < CompanionTextLimits.maxCssDeclarationsPerRule; i++)
          'x$i:1',
      ].join(';');
      expect(_style('p{$decls;font-style:italic}', _p).italic, isFalse);
      expect(_style('p{font-style:italic;$decls}', _p).italic, isTrue);
    });

    test('a style attribute over the limit is cut', () {
      final pad = 'x:1;' * (CompanionTextLimits.maxStyleAttributeChars ~/ 4);
      expect(_style('', _p, inline: '${pad}font-style:italic').italic, isFalse);
    });

    test('a pathological chapter degrades to no styles with a warning', () {
      // 3000 descendant selectors that all fail deep in the ancestor chain,
      // for 3000 deeply nested elements: far over the step budget.
      final css = StringBuffer();
      for (var i = 0; i < 3000; i++) {
        css.write(
          '.q$i span span span span span span span.z{font-style:italic}',
        );
      }
      final body = StringBuffer();
      for (var i = 0; i < 200; i++) {
        body.write('<span>');
      }
      for (var i = 0; i < 20000; i++) {
        body.write('<i class="z">t</i>');
      }
      for (var i = 0; i < 200; i++) {
        body.write('</span>');
      }
      final r = _styled('${css}i{font-weight:bold}', body.toString());
      expect(r.warnings, hasLength(1), reason: '${r.warnings}');
      expect(r.warnings.single, contains('no styles'));
      expect(_text(r), startsWith('t'));
    });
  });

  group('an EPUB', () {
    test('uses its linked style sheet and ignores floats', () async {
      final epub = await convertEpubBytes(
        epubWithChapters(
          {
            'c1':
                '<html $_xmlns><head>'
                '<link rel="stylesheet" type="text/css" href="style.css"/>'
                '</head><body><p class="i">Slanted</p>'
                '<p class="float">Floating</p><p class="gone">GONE</p>'
                '</body></html>',
          },
          stylesheets: {
            'style.css':
                '.i{font-style:italic} .float{float:left;position:absolute}'
                ' .gone{display:none}',
          },
        ),
      );
      final chapter = convertedChapters(epub).single;
      expect(chapter.blocks.map((b) => b.plainText), ['Slanted', 'Floating']);
      expect(
        (chapter.blocks.first as ParagraphBlock).spans.single,
        isA<StyledSpan>(),
      );
      expect(epub.result, isA<EpubContentConverted>());
      expect((epub.result as EpubContentConverted).failures, isEmpty);
    });
  });
}
