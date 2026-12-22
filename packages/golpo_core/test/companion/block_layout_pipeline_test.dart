// Layout survives the whole path (add-companion-texts task 2.25): EPUB,
// MOBI 6 and KF8 books with centred and indented paragraphs are converted,
// their images applied and their links resolved, and every step that
// rebuilds a block must keep its layout. A source scan fails when a block
// is rebuilt with anchors but without passing the layout on.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/epub_convert_support.dart';
import '../support/mobi_fixtures.dart';

const _css = '.c{text-align:center}.i{text-indent:32px;margin-left:16px}';

void _expectLayout(List<TextChapter> chapters) {
  final blocks = [for (final c in chapters) ...c.blocks];
  final centred = blocks.where(
    (b) => b.layout.alignment == BlockAlignment.center,
  );
  expect(centred, isNotEmpty, reason: 'no centred block survived');
  final indented = blocks.where(
    (b) => b.layout.indentSteps == 2 && b.layout.marginStartSteps >= 0,
  );
  expect(indented, isNotEmpty, reason: 'no indented block survived');
  // The link pass really ran over blocks that carry links.
  expect(
    blocks.any((b) => b.plainText.contains('dangling')),
    isTrue,
    reason: 'fixture lost its dangling link text',
  );
}

Future<MobiContentConverted> _mobi(Uint8List file) async {
  final opened = await MobiContainer.openBytes(file);
  final c = (opened as MobiOk<MobiContainer>).value;
  try {
    final r = await convertMobiContent(c);
    expect(r, isA<MobiContentConverted>(), reason: '$r');
    return r as MobiContentConverted;
  } finally {
    await c.close();
  }
}

String _doc(String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="utf-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title>'
    '$head</head><body aid="0">$body</body></html>';

void main() {
  test('EPUB: convert, images applied, links resolved', () async {
    final epub = await convertEpubBytes(
      epubWithChapters(
        {
          'c1':
              '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t'
              '</title><link rel="stylesheet" type="text/css" href="s.css"/>'
              '</head><body><p class="c"><img src="a.png" alt="Pic"/></p>'
              '<p class="c">Centred <a href="#nope">dangling</a></p>'
              '<p class="i">Indented text.</p></body></html>',
        },
        images: {'a.png': pngBytes},
        stylesheets: {'s.css': _css},
      ),
    );
    final resolved = resolveBookLinks(convertedChapters(epub)).chapters;
    _expectLayout(resolved);
  });

  test('MOBI 6: convert, links resolved', () async {
    final d = await _mobi(
      buildMobi(
        html:
            '<html><body><center>Centred <a href="#nope">dangling</a>'
            '</center><p width="2em" height="0">Indented text.</p>'
            '<p>Plain.</p></body></html>',
      ),
    );
    _expectLayout(resolveBookLinks(d.chapters).chapters);
  });

  test('KF8: a CSS flow styles the parts; links resolved', () async {
    final d = await _mobi(
      buildMobi(
        kf8Only: true,
        kf8: buildKf8Content(
          files: [
            _doc(
              '<p class="c">Centred <a href="#nope">dangling</a></p>'
              '<p class="i">Indented text.</p>',
              head:
                  '<link href="kindle:flow:0001?mime=text/css" '
                  'rel="stylesheet" type="text/css"/>',
            ),
          ],
          flows: const [_css],
        ),
      ),
    );
    _expectLayout(resolveBookLinks(d.chapters).chapters);
  });

  test('no source rebuilds a block with anchors but without its layout', () {
    final root = Directory(
      '${findRepoRoot().path}/packages/golpo_core/lib/src/companion',
    );
    final call = RegExp(
      r'\b(Paragraph|Heading|BlockQuote|List|Preformatted|HorizontalRule|'
      r'TextImage|Table)Block\(',
    );
    final offenders = <String>[];
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in call.allMatches(src)) {
        var depth = 0;
        var end = m.end - 1;
        for (; end < src.length; end++) {
          if (src[end] == '(') depth++;
          if (src[end] == ')' && --depth == 0) break;
        }
        final body = src.substring(m.end, end);
        if (body.contains('anchorIds:') && !body.contains('layout:')) {
          final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
          offenders.add('${f.path}:$line');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
