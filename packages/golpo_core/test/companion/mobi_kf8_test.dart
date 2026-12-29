// Tests of the KF8 reader and converter (add-companion-texts task 2.24):
// FDST flows, skeleton and fragment reassembly, kindle: links, CSS flows and
// embedded images, the table of contents sources against golden chapter
// lists, the choice of part in a combined file and the image base there,
// hostile tables, and seeded mutation fuzzing of the FDST, skeleton and
// fragment readers and the kindle: link parser.
//
// Golden files live in test/fixtures/text_reader/golden/kf8-*.chapters.json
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
    return await convertMobiContent(c);
  } finally {
    await c.close();
  }
}

Future<MobiContentConverted> _convert(Uint8List file) async {
  final r = await _result(file);
  expect(r, isA<MobiContentConverted>(), reason: '$r');
  return r as MobiContentConverted;
}

Future<MobiContentRefused> _refused(Uint8List file) async {
  final r = await _result(file);
  expect(r, isA<MobiContentRefused>(), reason: '$r');
  return r as MobiContentRefused;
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
  final file = File('$_golden/kf8-$name.chapters.json');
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

String _text(MobiContentConverted d) =>
    _all(d).map((b) => b.plainText).join('\n');

/// The structural rules every conversion keeps.
void _expectWellFormed(MobiContentConverted d) {
  final ids = <String>{};
  for (final c in d.chapters) {
    expect(ids.add(c.id), isTrue, reason: 'duplicate chapter ${c.id}');
    expect(RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(c.id), isTrue);
    expect(c.blocks, isNotEmpty, reason: 'chapter ${c.id} is empty');
    expect(c.title, isNotEmpty);
    expect(c.title.length, lessThanOrEqualTo(200));
    final anchors = <String>{};
    for (final b in c.blocks) {
      for (final a in b.anchorIds) {
        expect(anchors.add(a), isTrue, reason: 'anchor $a twice in ${c.id}');
        expect(RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(a), isTrue);
      }
    }
    for (final t in modelTargets(c.blocks)) {
      if (t is InternalLinkTarget) {
        final target = d.chapters.firstWhere((x) => x.id == t.chapterId);
        expect(target.blockOfAnchor(t.anchorId!), isNotNull, reason: '$t');
      }
    }
  }
  for (final c in d.chapters) {
    expect(decodeTextChapter(encodeTextChapter(c)), c);
  }
}

String _para(int n, [String topic = 'the harbour']) =>
    '<p aid="p$n">Paragraph $n tells of $topic, the boats and the long grey '
    'evening by the water, with gulls and rope and tar.</p>';

String _body(int paragraphs, [String topic = 'the harbour']) =>
    [for (var i = 1; i <= paragraphs; i++) _para(i, topic)].join();

String _doc(String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="utf-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title>'
    '$head</head><body aid="0">$body</body></html>';

/// The KF8 form of the MOBI 6 test novel: a title page, a contents page and
/// three chapters (the first under a part heading), one file each.
List<String> _novelFiles({bool contentsLinks = true}) => [
  _doc('<h1>THE HARBOUR BOOK</h1><p>A Golpo test novel.</p>'),
  _doc(
    '{{at:toc}}<h2>Contents</h2>'
    '${contentsLinks ? '<p><a href="{{pos:p1}}">Part One</a></p>'
              '<p><a href="{{pos:c1}}">Chapter 1. Arrival</a></p>'
              '<p><a href="{{pos:c2}}">Chapter 2. The Storm</a></p>'
              '<p><a href="{{pos:c3}}">Chapter 3. Home</a></p>' : ''}',
  ),
  _doc(
    '{{at:p1}}<h1>Part One</h1>{{at:c1}}<h2>Chapter 1. Arrival</h2>'
    '{{frag}}${_body(4)}',
  ),
  _doc(
    '{{at:c2}}<h2>Chapter 2. The Storm</h2>{{frag}}${_body(5, 'the storm')}',
  ),
  _doc('{{at:c3}}<h2>Chapter 3. Home</h2>${_body(3, 'home')}'),
];

const _novelNcx = [
  ('p1', 'Part One', 0),
  ('c1', 'Chapter 1. Arrival', 1),
  ('c2', 'Chapter 2. The Storm', 1),
  ('c3', 'Chapter 3. Home', 1),
];

/// The MOBI 6 form of the same novel, as mobi_convert_test.dart builds it.
String _mobi6Novel() => withFilepos(
  '<html><head><guide></guide></head><body>'
  '<h1>THE HARBOUR BOOK</h1><p>A Golpo test novel.</p>'
  '<mbp:pagebreak/>{{at:toc}}<h2>Contents</h2>'
  '<p><a filepos={{pos:p1}}>Part One</a></p>'
  '<p><a filepos={{pos:c1}}>Chapter 1. Arrival</a></p>'
  '<p><a filepos={{pos:c2}}>Chapter 2. The Storm</a></p>'
  '<p><a filepos={{pos:c3}}>Chapter 3. Home</a></p>'
  '<mbp:pagebreak/>{{at:p1}}<h1>Part One</h1>{{at:c1}}<h2>Chapter 1. Arrival</h2>'
  '${_body(4)}'
  '<mbp:pagebreak/>{{at:c2}}<h2>Chapter 2. The Storm</h2>${_body(5, 'the storm')}'
  '<mbp:pagebreak/>{{at:c3}}<h2>Chapter 3. Home</h2>${_body(3, 'home')}'
  '</body></html>',
).replaceAll(' aid="p1"', '').replaceAll(RegExp(r' aid="p\d+"'), '');

Uint8List _kf8Book(
  Kf8Content content, {
  List<Uint8List> images = const [],
  int compression = MobiCodes.palmDoc,
  String title = 'The Harbour Book',
}) => buildMobi(
  kf8: content,
  kf8Only: true,
  images: images,
  compression: compression,
  title: title,
);

void main() {
  group('reassembly', () {
    test('fragments go back into their skeletons in order', () async {
      final content = buildKf8Content(
        files: [
          _doc('<h1>One</h1>{{frag}}<p>Alpha</p>{{frag}}<p>Beta</p>'),
          _doc('<h1>Two</h1><p>Gamma</p>'),
        ],
        fragmentBytes: 7,
      );
      final d = await _convert(_kf8Book(content));
      expect(_all(d).map((b) => b.plainText).toList(), [
        'One',
        'Alpha',
        'Beta',
        'Two',
        'Gamma',
      ]);
      _expectWellFormed(d);
    });

    test('the reader rebuilds the original documents byte for byte', () {
      final files = [
        _doc('<h1>One</h1>{{frag}}<p>Alpha é</p>{{frag}}<p>Beta</p>'),
        _doc('<p>Gamma</p>'),
        _doc(''),
      ];
      final content = buildKf8Content(files: files, fragmentBytes: 5);
      final flows = (parseKf8Fdst(
        content.fdst,
        content.text.length,
      ) as MobiOk<List<Kf8Flow>>).value;
      expect(flows, hasLength(1));
      final skeleton = (parseMobiIndex(
        main: content.skeleton[0],
        dataRecords: [content.skeleton[1]],
        labelRecords: const [],
        encoding: MobiTextEncoding.utf8,
      ) as MobiOk<MobiIndex>).value;
      final fragments = (parseMobiIndex(
        main: content.fragments[0],
        dataRecords: [content.fragments[1]],
        labelRecords: [content.fragments[2]],
        encoding: MobiTextEncoding.utf8,
      ) as MobiOk<MobiIndex>).value;
      final text = assembleKf8Text(
        content.text,
        (kf8SkeletonTable(skeleton) as MobiOk<List<Kf8Skeleton>>).value,
        (kf8FragmentTable(fragments) as MobiOk<List<Kf8Fragment>>).value,
      );
      expect(text, isA<MobiOk<Kf8Text>>(), reason: '$text');
      final parts = (text as MobiOk<Kf8Text>).value.parts;
      expect(
        [for (final p in parts) utf8.decode(p.bytes)],
        [for (final f in files) f.replaceAll('{{frag}}', '')],
      );
    });

    test('aid attributes are not carried into the model', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: [_doc('<p aid="7" id="x">One</p>')])),
      );
      for (final s in modelStrings(_all(d))) {
        expect(s, isNot(contains('aid')));
      }
      expect(_all(d).single.anchorIds.single, isNot('7'));
    });

    test('a book with no FDST or skeleton index is one document', () async {
      final d = await _convert(
        buildMobi(html: _doc('<h1>Only</h1><p>Text</p>'), kf8Only: true),
      );
      expect(_text(d), contains('Only'));
      _expectWellFormed(d);
    });
  });

  group('table of contents sources', () {
    test('NCX entries by fragment position become chapters', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), ncx: _novelNcx)),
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
    });

    test('NCX entries by flow position give the same chapters', () async {
      final byFid = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), ncx: _novelNcx)),
      );
      final byPos = await _convert(
        _kf8Book(
          buildKf8Content(
            files: _novelFiles(),
            ncx: _novelNcx,
            ncxByPosition: true,
          ),
        ),
      );
      expect(_chaptersJson(byPos), _chaptersJson(byFid));
    });

    test('the chapter list matches the MOBI 6 form of the book', () async {
      final kf8 = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), ncx: _novelNcx)),
      );
      final html = _mobi6Novel();
      final opened = await MobiContainer.openBytes(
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
      final c = (opened as MobiOk<MobiContainer>).value;
      final mobi6 = await convertMobi6Content(c) as MobiContentConverted;
      await c.close();
      expect(_titles(kf8), _titles(mobi6));
      expect(
        [for (final ch in kf8.chapters) ch.blocks.length],
        [for (final ch in mobi6.chapters) ch.blocks.length],
      );
    });

    test('the guide contents page gives the chapters by its links', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), guideToc: 'toc')),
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

    test('without an index, parts and headings give the chapters', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(contentsLinks: false))),
      );
      expect(d.tocSource, MobiTocSource.pageBreaksAndHeadings);
      _expectWellFormed(d);
      _expectGolden('page-breaks-and-headings', d);
    });

    test('one part with no structure is one chapter', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: [_doc(_body(3))]), title: 'Plain'),
      );
      expect(d.tocSource, MobiTocSource.singleChapter);
      expect(_titles(d), ['Plain']);
      _expectWellFormed(d);
      _expectGolden('single', d);
    });

    test('a broken NCX index falls back with a warning', () async {
      final content = buildKf8Content(files: _novelFiles(), ncx: _novelNcx);
      final broken = content.copyWith(
        ncx: [Uint8List.fromList('INDX'.codeUnits), ...content.ncx!.skip(1)],
      );
      final d = await _convert(_kf8Book(broken));
      expect(d.tocSource, isNot(MobiTocSource.ncx));
      expect(d.warnings.join(), contains('NCX'));
      _expectWellFormed(d);
    });
  });

  group('kindle: references', () {
    test('kindle:pos links lead to the block at that position', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), ncx: _novelNcx)),
      );
      final contents = d.chapters.first;
      final targets = modelTargets(contents.blocks)
          .whereType<InternalLinkTarget>()
          .toList();
      expect(targets, hasLength(4));
      final at = [
        for (final t in targets)
          d.chapters
              .firstWhere((c) => c.id == t.chapterId)
              .blocks[d.chapters
                  .firstWhere((c) => c.id == t.chapterId)
                  .blockOfAnchor(t.anchorId!)!]
              .plainText,
      ];
      expect(at, [
        'Part One',
        'Chapter 1. Arrival',
        'Chapter 2. The Storm',
        'Chapter 3. Home',
      ]);
      _expectWellFormed(d);
    });

    test(
      'a link to a position mid-paragraph lands on that paragraph',
      () async {
        final d = await _convert(
          _kf8Book(
            buildKf8Content(
              files: [
                _doc('<p><a href="{{pos:x}}">see</a></p>'),
                _doc('<p>First</p><p>Second <b>bold</b> te{{at:x}}xt</p>'),
              ],
            ),
          ),
        );
        final t = modelTargets(_all(d)).whereType<InternalLinkTarget>().single;
        final c = d.chapters.firstWhere((c) => c.id == t.chapterId);
        expect(
          c.blocks[c.blockOfAnchor(t.anchorId!)!].plainText,
          'Second bold text',
        );
      },
    );

    test('unknown and unresolvable kindle: links become plain text', () async {
      final d = await _convert(
        _kf8Book(
          buildKf8Content(
            files: [
              _doc(
                '<p><a href="kindle:pos:fid:00ZZ:off:0000000000">far</a> '
                '<a href="kindle:pos:fid:0000:off:0000000000">here</a> '
                '<a href="kindle:other:1">odd</a> '
                '<a href="kindle:pos:fid:0001:off:00000VVVVV">past</a></p>',
              ),
            ],
          ),
        ),
      );
      expect(_text(d), 'far here odd past');
      final targets = modelTargets(_all(d)).toList();
      expect(targets.length, lessThanOrEqualTo(1)); // only "here" may link
      _expectWellFormed(d);
    });

    test('kindle:flow style sheets apply; other flows are ignored', () async {
      final d = await _convert(
        _kf8Book(
          buildKf8Content(
            files: [
              _doc(
                '<p class="gone">Hidden</p><p class="b">Bold</p>'
                '<p class="svg">Kept</p>',
                head:
                    '<link href="kindle:flow:0001?mime=text/css" '
                    'rel="stylesheet" type="text/css"/>'
                    '<link href="kindle:flow:0002?mime=image/svg+xml" '
                    'rel="stylesheet" type="text/css"/>',
              ),
            ],
            flows: [
              '.gone { display: none } .b { font-weight: bold }',
              '<svg xmlns="http://www.w3.org/2000/svg">.svg{display:none}</svg>',
            ],
          ),
        ),
      );
      expect(_text(d), 'Bold\nKept');
      final styles = [
        for (final s in modelSpans(_all(d)))
          if (s is StyledSpan) s.style,
      ];
      expect(styles, contains(TextSpanStyle.strong));
    });

    test('a style sheet flow over the size limit is ignored', () async {
      final big = '.gone { display: none }${' ' * (1024 * 1024)}';
      final d = await _convert(
        _kf8Book(
          buildKf8Content(
            files: [
              _doc(
                '<p class="gone">Shown</p>',
                head:
                    '<link href="kindle:flow:0001?mime=text/css" '
                    'rel="stylesheet" type="text/css"/>',
              ),
            ],
            flows: [big],
          ),
          compression: MobiCodes.none,
        ),
      );
      expect(_text(d), 'Shown');
      expect(d.warnings.join(), contains('size limit'));
    });

    test('kindle:embed images are referenced by resource record', () async {
      final d = await _convert(
        _kf8Book(
          buildKf8Content(
            files: [
              _doc(
                '<p><img src="kindle:embed:0002?mime=image/jpeg" alt="Two"/>'
                '</p><p><img src="kindle:embed:0001?mime=image/png"/></p>'
                '<p><img src="kindle:embed:0009?mime=image/png" alt="Gone"/>'
                '</p><svg xmlns="http://www.w3.org/2000/svg" '
                'xmlns:xlink="http://www.w3.org/1999/xlink"><image '
                'xlink:href="kindle:embed:0001?mime=image/png"/></svg>',
              ),
            ],
          ),
          images: [pngBytes, jpegBytes],
        ),
      );
      final images = modelBlocks(_all(d)).whereType<TextImageBlock>().toList();
      expect(images.map((i) => i.path), [
        'img/mobi-00002.jpg',
        'img/mobi-00001.png',
        'img/mobi-00001.png',
      ]);
      expect(d.images.map((i) => (i.path, i.number, i.mediaType)), [
        ('img/mobi-00002.jpg', 1, 'image/jpeg'),
        ('img/mobi-00001.png', 0, 'image/png'),
      ]);
      expect(d.warnings.join(), contains('kindle:embed:9'));
    });

    test('the link parser reads base 32 and refuses anything else', () {
      expect(
        parseKindleLink('kindle:pos:fid:000V:off:0000000010'),
        isA<KindlePosition>()
            .having((p) => p.fragment, 'fragment', 31)
            .having((p) => p.offset, 'offset', 32),
      );
      expect(
        parseKindleLink('kindle:embed:0010?mime=image/jpeg'),
        isA<KindleEmbed>()
            .having((e) => e.resource, 'resource', 32)
            .having((e) => e.mediaType, 'mime', 'image/jpeg'),
      );
      expect(
        parseKindleLink('kindle:flow:0001?mime=text/css'),
        isA<KindleFlow>().having((f) => f.flow, 'flow', 1),
      );
      for (final bad in [
        'kindle:pos:fid:000W:off:0',
        'kindle:pos:fid::off:1',
        'kindle:pos:fid:0001:off:00000000000',
        'kindle:embed:',
        'kindle:embed:0001?mime=<script>',
        'kindle:flow:1?x=y',
        'javascript:kindle:embed:1',
        'kindle:${'0' * 300}',
      ]) {
        expect(parseKindleLink(bad), isNull, reason: bad);
      }
    });
  });

  group('combined files', () {
    Uint8List combined({
      Kf8Content? kf8,
      int? kf8FirstImage,
      List<Uint8List> images = const [],
      int encryption = 0,
    }) => buildMobi(
      html: '<body><h1>Six</h1>${_body(2)}</body>',
      kf8:
          kf8 ??
          buildKf8Content(files: [_doc('<h1>Eight</h1><p>KF8 text</p>')]),
      images: images,
      kf8FirstImage: kf8FirstImage,
      encryption: encryption,
    );

    test('the KF8 part is converted when it converts cleanly', () async {
      final d = await _convert(combined());
      expect(_all(d).first.plainText, 'Eight');
      expect(d.warnings.join(), contains('KF8 part was converted'));
      _expectWellFormed(d);
    });

    test('a KF8 part that fails gives way to the MOBI 6 part', () async {
      final content = buildKf8Content(
        files: [_doc('<h1>Eight</h1>'), _doc('<p>More</p>')],
      );
      // The second skeleton now starts inside the first.
      final skel = buildKf8SkeletonIndex([
        ('SKEL0000000000', 1, 0, 10),
        ('SKEL0000000001', 1, 5, 10),
      ]);
      final d = await _convert(combined(kf8: content.copyWith(skeleton: skel)));
      expect(_all(d).first.plainText, 'Six');
      expect(d.warnings.join(), contains('KF8 part was not used'));
    });

    test('a KF8-only file with a broken table is refused, typed', () async {
      final content = buildKf8Content(
        files: [_doc('<h1>Eight</h1>'), _doc('<p>More</p>')],
      );
      final skel = buildKf8SkeletonIndex([
        ('SKEL0000000000', 1, 0, 10),
        ('SKEL0000000001', 1, 5, 10),
      ]);
      final r = await _refused(_kf8Book(content.copyWith(skeleton: skel)));
      expect(r.problem, MobiProblem.corrupt);
      expect(r.detail, isNot(startsWith('unexpected')));
    });

    for (final (name, field) in [
      ('absolute', null),
      ('missing', -1),
      ('pointing at the KF8 text', 1),
    ]) {
      test('kindle:embed counts from the MOBI 6 first image '
          '(KF8 header field $name)', () async {
        // libmobi's reading of a combined file: images are stored once,
        // before the boundary, and numbered from the MOBI 6 header's first
        // image record; the KF8 header's own field is not used.
        final file = combined(
          kf8: buildKf8Content(
            files: [
              _doc('<p><img src="kindle:embed:0002?mime=image/jpeg"/></p>'),
            ],
          ),
          images: [pngBytes, jpegBytes],
          kf8FirstImage: field,
        );
        final opened =
            (await MobiContainer.openBytes(file)) as MobiOk<MobiContainer>;
        final first = opened.value.mobi6!.firstImageRecord!;
        expect(opened.value.kf8, isNotNull);
        await opened.value.close();
        final d = await _convert(file);
        expect(d.images.single.recordIndex, first + 1);
        expect(d.images.single.mediaType, 'image/jpeg');
        expect(d.images.single.path, 'img/mobi-00002.jpg');
      });
    }

    test('an encrypted KF8 part is the DRM refusal', () async {
      final opened = await MobiContainer.openBytes(combined(encryption: 2));
      expect(opened, isA<MobiFailure<MobiContainer>>());
      expect(
        (opened as MobiFailure<MobiContainer>).problem,
        MobiProblem.encrypted,
      );
    });

    test('the KF8-only file now converts and carries the version', () async {
      final d = await _convert(
        _kf8Book(buildKf8Content(files: _novelFiles(), ncx: _novelNcx)),
      );
      expect(d.document.converterVersion, mobiConverterVersion);
      expect(mobiConverterVersion, 5);
      expect(d.document.title, 'The Harbour Book');
    });
  });

  group('hostile tables', () {
    final files = [
      _doc('<h1>One</h1>{{frag}}<p>Alpha</p>'),
      _doc('<h1>Two</h1>{{frag}}<p>Beta</p>'),
    ];
    // Two flows, so the header's flow count makes the FDST record read.
    final content = buildKf8Content(files: files, flows: const ['p { }']);

    Future<void> expectRefused(Kf8Content c, Set<MobiProblem> problems) async {
      final r = await _refused(_kf8Book(c));
      expect(problems, contains(r.problem), reason: '$r');
      expect(r.detail, isNot(startsWith('unexpected')));
    }

    test('fragments out of order, of another part or past the text', () async {
      final ok = (parseMobiIndex(
        main: content.fragments[0],
        dataRecords: [content.fragments[1]],
        labelRecords: [content.fragments[2]],
        encoding: MobiTextEncoding.utf8,
      ) as MobiOk<MobiIndex>).value;
      final f = (kf8FragmentTable(ok) as MobiOk<List<Kf8Fragment>>).value;
      List<Kf8FragmentSpec> specs() => [
        for (final x in f)
          (x.insertPosition, 'P', x.fileNumber, x.sequence, x.start, x.length),
      ];
      final cases = <String, List<Kf8FragmentSpec>>{
        'sequence backwards': [
          for (final (i, s) in specs().indexed)
            (s.$1, s.$2, s.$3, i == 1 ? 0 : s.$4, s.$5, s.$6),
        ],
        'another part': [
          for (final (i, s) in specs().indexed)
            (s.$1, s.$2, i == 0 ? 1 : s.$3, s.$4, s.$5, s.$6),
        ],
        'past the text': [
          for (final (i, s) in specs().indexed)
            (s.$1, s.$2, s.$3, s.$4, s.$5, i == 1 ? 1 << 30 : s.$6),
        ],
        'insert outside the part': [
          for (final (i, s) in specs().indexed)
            (i == 0 ? 1 << 20 : s.$1, s.$2, s.$3, s.$4, s.$5, s.$6),
        ],
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        await expectRefused(
          content.copyWith(fragments: buildKf8FragmentIndex(value)),
          {MobiProblem.corrupt, MobiProblem.truncated},
        );
        expect(key, isNotEmpty);
      }
    });

    test('skeletons overlapping, backwards, past the text or too many '
        'fragments', () async {
      for (final skel in [
        [('S0', 1, 0, 10), ('S1', 1, 5, 10)],
        [('S0', 1, 200, 10), ('S1', 1, 0, 10)],
        [('S0', 1, 0, 1 << 30)],
        [('S0', 9, 0, 10)],
        [('S0', 1 << 20, 0, 10)],
      ]) {
        await expectRefused(
          content.copyWith(skeleton: buildKf8SkeletonIndex(skel)),
          {MobiProblem.corrupt, MobiProblem.truncated, MobiProblem.overLimit},
        );
      }
    });

    test('a broken FDST record', () async {
      Uint8List fdst(List<int> words) => Uint8List.fromList([
        ...'FDST'.codeUnits,
        for (final w in words) ...[
          w >> 24 & 255,
          w >> 16 & 255,
          w >> 8 & 255,
          w & 255,
        ],
      ]);
      final len = content.text.length;
      for (final bad in [
        fdst([12, 2, 0, 10, 5, len]), // overlapping
        fdst([12, 2, 0, len, len, len + 1]), // past the text
        fdst([12, 9, 0, len]), // table cut off
        fdst([12, 100000, 0, len]), // too many flows
        Uint8List.fromList('FDSX'.codeUnits + List.filled(20, 0)),
      ]) {
        expect(parseKf8Fdst(bad, len), isA<MobiFailure<List<Kf8Flow>>>());
        await expectRefused(content.copyWith(fdst: bad), {
          MobiProblem.corrupt,
          MobiProblem.truncated,
          MobiProblem.overLimit,
        });
      }
    });

    test('hostile markup in a KF8 book leaves nothing executable', () async {
      const hostile = [
        '<script>EVIL_SCRIPT()</script>',
        '<style>p{background:url(EVIL_STYLE)}</style>',
        '<iframe src="https://EVIL_IFRAME.example/">EVIL_IFRAME_TEXT</iframe>',
        '<object data="EVIL.swf">EVIL_OBJ</object>',
        '<p onclick="EVIL_ONCLICK()" style="x:url(EVIL_STYLE_ATTR)">Visible</p>',
        '<a href="javascript:EVIL_JS()">js</a>',
        '<a href="kindle:pos:fid:EVIL:off:0">kp</a>',
        '<a href="kindle:embed:0001?mime=text/html">em</a>',
        '<img src="https://tracker.example/EVIL_PIXEL.gif" alt="EVIL_ALT"/>',
        '<img src="kindle:embed:00EV?mime=image/png" alt="EVIL_MISSING"/>',
        '<img src="kindle:flow:0001?mime=text/css" alt="EVIL_FLOW"/>',
        '<link rel="stylesheet" href="https://EVIL_CSS.example/x.css"/>',
        '<svg xmlns="http://www.w3.org/2000/svg"><script>EVIL_SVG</script>'
            '<foreignObject>EVIL_FO</foreignObject></svg>',
        '<form action="https://EVIL_FORM.example/"><input value="EVIL_INPUT"/>'
            '</form>',
        '<p aid="EVIL_AID">Aid</p>',
      ];
      final body = StringBuffer();
      var n = 0;
      for (final h in hostile) {
        body.write('<p>Visible ${n++}</p><div>$h</div>');
      }
      final d = await _convert(
        _kf8Book(
          buildKf8Content(
            files: [
              _doc(
                body.toString(),
                head:
                    '<script>EVIL_HEAD</script>'
                    '<link href="kindle:flow:0001?mime=text/css" '
                    'rel="stylesheet" type="text/css"/>',
              ),
            ],
            flows: ['p { background: url(EVIL_FLOW_URL) }'],
          ),
          images: [pngBytes],
        ),
      );
      final blocks = _all(d);
      for (final s in modelStrings(blocks)) {
        expect(s, isNot(contains('EVIL')), reason: 'survived: "$s"');
      }
      expect(modelTargets(blocks).whereType<ExternalLinkTarget>(), isEmpty);
      for (final x in modelBlocks(blocks)) {
        if (x is TextImageBlock) {
          expect(TextImageBlock.isSafePath(x.path), isTrue);
        }
      }
      for (var i = 0; i < hostile.length; i++) {
        expect(_text(d), contains('Visible $i'));
      }
      _expectWellFormed(d);
    });
  }, tags: 'security');

  group('fuzzing', () {
    Uint8List mutate(Random r, List<int> source) {
      final b = List<int>.of(source);
      final edits = 1 + r.nextInt(6);
      for (var e = 0; e < edits && b.isNotEmpty; e++) {
        final at = r.nextInt(b.length);
        switch (r.nextInt(4)) {
          case 0:
            b[at] = r.nextInt(256);
          case 1:
            b[at] = const [0, 0x7F, 0x80, 0xFF][r.nextInt(4)];
          case 2:
            b.removeRange(at, min(b.length, at + 1 + r.nextInt(8)));
          default:
            b.insert(at, r.nextInt(256));
        }
      }
      return Uint8List.fromList(b);
    }

    final content = buildKf8Content(
      files: _novelFiles(),
      ncx: _novelNcx,
      guideToc: 'toc',
      fragmentBytes: 64,
      flows: ['h2 { font-style: italic }'],
    );

    test('mutated FDST, skeleton and fragment records give typed outcomes '
        'and a well-formed model', () async {
      final r = Random(224);
      var converted = 0;
      for (var i = 0; i < 240; i++) {
        final which = r.nextInt(5);
        final c = switch (which) {
          0 => content.copyWith(fdst: mutate(r, content.fdst)),
          1 => content.copyWith(
            skeleton: [mutate(r, content.skeleton[0]), content.skeleton[1]],
          ),
          2 => content.copyWith(
            skeleton: [content.skeleton[0], mutate(r, content.skeleton[1])],
          ),
          3 => content.copyWith(
            fragments: [
              content.fragments[0],
              mutate(r, content.fragments[1]),
              content.fragments[2],
            ],
          ),
          _ => content.copyWith(
            fragments: [
              mutate(r, content.fragments[0]),
              content.fragments[1],
              content.fragments[2],
            ],
          ),
        };
        final result = await _result(_kf8Book(c, compression: MobiCodes.none));
        switch (result) {
          case MobiContentConverted():
            converted++;
            _expectWellFormed(result);
          case MobiContentRefused(:final detail):
            expect(detail, isNot(startsWith('unexpected')), reason: detail);
        }
      }
      expect(converted, greaterThan(0));
    });

    test('mutated text with valid tables gives a well-formed model', () async {
      final r = Random(2240);
      final flow = content.text;
      for (var i = 0; i < 60; i++) {
        final text = Uint8List.fromList(flow);
        for (var e = 0; e < 1 + r.nextInt(12); e++) {
          text[r.nextInt(text.length)] = const [
            0x3C,
            0x3E,
            0x22,
            0x26,
            0x2F,
            0x00,
            0xFF,
          ][r.nextInt(7)];
        }
        final result = await _result(
          _kf8Book(content.copyWith(text: text), compression: MobiCodes.none),
        );
        expect(result, isA<MobiContentConverted>(), reason: 'case $i: $result');
        _expectWellFormed(result as MobiContentConverted);
      }
    });

    test('the pure readers never throw on mutated records', () {
      final r = Random(22400);
      for (var i = 0; i < 600; i++) {
        final fdst = mutate(r, content.fdst);
        expect(
          parseKf8Fdst(fdst, content.text.length),
          anyOf(
            isA<MobiOk<List<Kf8Flow>>>(),
            isA<MobiFailure<List<Kf8Flow>>>(),
          ),
        );
        final recs = r.nextBool() ? content.skeleton : content.fragments;
        final index = parseMobiIndex(
          main: r.nextBool() ? mutate(r, recs[0]) : recs[0],
          dataRecords: [mutate(r, recs[1])],
          labelRecords: recs.length > 2 ? [recs[2]] : const [],
          encoding: MobiTextEncoding.utf8,
        );
        if (index case MobiOk(:final value)) {
          final s = kf8SkeletonTable(value);
          final f = kf8FragmentTable(value);
          for (final x in [s, f]) {
            if (x case MobiFailure(:final detail)) {
              expect(detail, isNot(startsWith('unexpected')));
            }
          }
          if ((s, f) case (MobiOk(value: final sk), MobiOk(value: final fr))) {
            final a = assembleKf8Text(content.text, sk, fr);
            if (a case MobiFailure(:final detail)) {
              expect(detail, isNot(startsWith('unexpected')));
            }
          }
        }
      }
    });

    test('the kindle: link parser and scanner never throw', () {
      final r = Random(2241);
      final seeds = utf8.encode(
        'kindle:pos:fid:0001:off:000000000A kindle:embed:0002?mime=image/png '
        'kindle:flow:0001?mime=text/css',
      );
      for (var i = 0; i < 2000; i++) {
        final bytes = mutate(r, seeds);
        for (final link in scanKindleLinks(bytes, 100)) {
          switch (link) {
            case KindlePosition(:final fragment, :final offset):
              expect(fragment, greaterThanOrEqualTo(0));
              expect(offset, greaterThanOrEqualTo(0));
            case KindleFlow(:final flow):
              expect(flow, greaterThanOrEqualTo(0));
            case KindleEmbed(:final resource):
              expect(resource, greaterThanOrEqualTo(0));
          }
        }
        parseKindleLink(latin1.decode(bytes));
      }
    });

    test('anchors are placed inside the body and outside tags', () {
      final r = Random(2242);
      final doc = utf8.encode(
        _doc('<p class="a&quot;>">One <!-- c<>  --> two</p><![CDATA[x<y]]>'),
      );
      for (var i = 0; i < 300; i++) {
        final bytes = r.nextInt(3) == 0
            ? mutate(r, doc)
            : Uint8List.fromList(doc);
        final at = r.nextInt(bytes.length + 10) - 5;
        final out = injectKf8Anchors(bytes, [(at, 'kf8pos-$i')]);
        expect(out.length, bytes.length + '<a id="kf8pos-$i"></a>'.length);
        if (identical(bytes, doc) || bytes.length == doc.length) {
          final s = utf8.decode(out, allowMalformed: true);
          final p = s.indexOf('<a id="kf8pos-$i">');
          expect(p, greaterThanOrEqualTo(s.indexOf('<body')));
        }
      }
    });
  });
}
