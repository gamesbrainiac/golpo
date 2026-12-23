// Tests of the TXT converter (add-companion-texts task 2.9): paragraphs,
// reflow, scored headings, Gutenberg markers, fallback and robustness.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/text_reader_fixtures.dart';

final _dir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/text_reader';

String _fixture(String name) => File('$_dir/$name').readAsStringSync();

String _chaptersJson(TextDocument d) {
  final list = [
    for (final c in d.chapters)
      {
        'id': c.id,
        'title': c.title,
        'blocks': c.blocks.length,
        'words': c.blocks
            .map(
              (b) => b.plainText
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .length,
            )
            .fold<int>(0, (a, b) => a + b),
        'first': c.blocks
            .whereType<ParagraphBlock>()
            .map((b) => b.plainText)
            .map((t) => t.length > 40 ? t.substring(0, 40) : t)
            .firstOrNull,
      },
  ];
  return '${const JsonEncoder.withIndent('  ').convert({'title': d.title, 'chapters': list})}\n';
}

void _golden(String name, TextDocument d) {
  final file = File('$_dir/golden/$name.chapters.json');
  final json = _chaptersJson(d);
  if (Platform.environment['GOLDEN_UPDATE'] == '1') {
    file.writeAsStringSync(json);
  }
  expect(json, file.readAsStringSync());
}

List<String> _titles(TextDocument d) => [for (final c in d.chapters) c.title];

bool _noBreaks(TextDocument d) =>
    d.chapters.every((c) => c.blocks.every((b) => !b.plainText.contains('\n')));

void main() {
  test('27 chapters are detected with their titles', () {
    final d = convertTxt(chapterHeadingsTxt(), title: 'A Tiny Serial');
    expect(d.chapters, hasLength(27));
    expect(_titles(d).first, 'CHAPTER I.');
    expect(_titles(d).last, 'CHAPTER XXVII.');
    expect(d.chapters.first.blocks.first, isA<HeadingBlock>());
    expect(d.chapters.first.blocks.first.anchorIds, ['start']);
    expect(_noBreaks(d), isTrue);
    _golden('chapter-headings-27', d);
  });

  test('hard wrapped lines are joined, never across a blank line', () {
    final d = convertTxt(hardWrappedTxt());
    expect(d.chapters, hasLength(1));
    final blocks = d.chapters.single.blocks;
    expect(blocks, hasLength(2));
    expect(_noBreaks(d), isTrue);
    expect(blocks[0].plainText, startsWith('This paragraph was wrapped'));
    expect(blocks[0].plainText, endsWith('again before showing it.'));
  });

  test('short lines of verse keep their breaks, wrapped prose is joined', () {
    final prose = List.generate(
      6,
      (i) =>
          '${List.filled(11, 'word').join(' ')} and then\nsome more words here that wrap again as well\n',
    );
    final text = '${prose.join('\n')}\nRoses are red\nViolets are blue\n';
    final d = convertTxt(text);
    final blocks = d.chapters.single.blocks;
    expect(blocks.last.plainText, 'Roses are red\nViolets are blue');
  });

  test('unwrapped text keeps single line breaks of a paragraph', () {
    final d = convertTxt('First line\nSecond line\n\nNext.');
    expect(d.chapters.single.blocks.first.plainText, 'First line\nSecond line');
  });

  test('no headings gives one chapter with the given title', () {
    final d = convertTxt(noHeadingsTxt(), title: 'Quiet Harbour');
    expect(_titles(d), ['Quiet Harbour']);
    expect(d.chapters.single.blocks, hasLength(3));
    _golden(
      'no-headings',
      convertTxt(_fixture('no-headings.txt'), title: 'Quiet Harbour'),
    );
  });

  test('fallback title without a title', () {
    final d = convertTxt('Just some words.');
    expect(_titles(d), [CompanionTextLimits.txtFallbackTitle]);
  });

  test('Gutenberg markers bound the body and name the book', () {
    final d = convertTxt(_fixture('harbour-lights.txt'));
    expect(_titles(d), ['CHAPTER I.', 'CHAPTER II.']);
    expect(d.title, 'Harbour Lights (a Golpo test text)');
    final all = d.chapters
        .expand((c) => c.blocks)
        .map((b) => b.plainText)
        .join(' ');
    expect(all, isNot(contains('GUTENBERG')));
    _golden('harbour-lights', d);
  });

  test('older marker variants', () {
    const text =
        'Title: Old Book\n\n*END*THE SMALL PRINT! FOR PUBLIC DOMAIN\n\nBody text here.\n\n'
        'End of the Project Gutenberg Etext of Old Book\n\nLicense text.\n';
    final d = convertTxt(text);
    expect(d.title, 'Old Book');
    expect(d.chapters.single.blocks.map((b) => b.plainText), [
      'Body text here.',
    ]);
  });

  test('table of contents, running headers, prose and page numbers', () {
    final d = convertTxt(
      _fixture('toc-and-headers.txt'),
      title: 'Harbour Times',
    );
    expect(_titles(d), [
      'CHAPTER I. The Boats',
      'CHAPTER II. The Letter',
      'CHAPTER III. The Storm',
      'CHAPTER IV. The Return',
      'EPILOGUE',
    ]);
    _golden('toc-and-headers', d);
  });

  test('a lone heading is not enough for a chapter list', () {
    final d = convertTxt('CHAPTER I.\n\n${'word ' * 40}\n', title: 'Solo');
    expect(_titles(d), ['Solo']);
  });

  test('part followed by chapter merge into one chapter', () {
    final body =
        'The harbour lay quiet under the evening sky and the boats rocked. ' *
        3;
    final text =
        'PART ONE\n\nCHAPTER I.\n\n$body\n\nCHAPTER II.\n\n$body\n\nCHAPTER III.\n\n$body\n';
    final d = convertTxt(text, title: 'T');
    expect(_titles(d), ['PART ONE: CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.']);
  });

  test('empty, blank, controls and mixed line endings give typed results', () {
    expect(convertTxt('').chapters, isEmpty);
    expect(convertTxt('  \n\n \r\n \f ').chapters, isEmpty);
    final d = convertTxt(
      '\uFEFFHello\x00 world\r\nline two\rline three\f\fnew page',
    );
    expect(d.chapters.single.blocks.map((b) => b.plainText), [
      'Hello world\nline two\nline three',
      'new page',
    ]);
  });

  test('one enormous line is split and bounded', () {
    final text = '${'abcdefghi ' * 1000000}tail';
    final sw = Stopwatch()..start();
    final d = convertTxt(text);
    // Bounded, not a tight budget: under `make check` (GOLPO_GATE) several suites share the
    // machine, so the reference is 30 s there and 10 s alone; CI gets the shared allowance on top.
    // A quadratic split of this 10 MB line would take minutes, so this still catches it.
    final underGate = Platform.environment['GOLPO_GATE'] == '1';
    expect(
      sw.elapsed,
      lessThan(budget(Duration(seconds: underGate ? 30 : 10))),
    );
    for (final c in d.chapters) {
      for (final b in c.blocks) {
        expect(
          b.plainText.length,
          lessThanOrEqualTo(CompanionTextLimits.txtMaxParagraphChars),
        );
      }
    }
    expect(d.chapters.length, greaterThanOrEqualTo(1));
  });

  test('a ten megabyte text without a newline and unbroken words', () {
    final d = convertTxt('x' * 10000000);
    expect(d.chapters, isNotEmpty);
    expect(
      d.chapters.every(
        (c) => c.blocks.every(
          (b) => b.plainText.length <= CompanionTextLimits.txtMaxParagraphChars,
        ),
      ),
      isTrue,
    );
  });

  test('very long chapters are split into numbered sections', () {
    final para = '${'lorem ipsum ' * 400}\n\n';
    final d = convertTxt(para * 400, title: 'Long');
    expect(d.chapters.length, greaterThan(1));
    expect(d.chapters.first.title, 'Long');
    expect(d.chapters[1].title, 'Long (2)');
    expect({for (final c in d.chapters) c.id}.length, d.chapters.length);
  });

  test(
    'thousands of blank lines are cheap and the result is deterministic',
    () {
      final text = '${'\n' * 100000}Hello${'\n' * 100000}World\n';
      final a = convertTxt(text);
      expect(a.chapters.single.blocks, hasLength(2));
      expect(convertTxt(text), a);
    },
  );

  test('the converter class writes the cache', () async {
    final tmp = Directory.systemTemp.createTempSync('txt-209-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    const fs = IoImportFileSystem();
    final r = await const TxtTextConverter().convert(
      TextConversionRequest(
        format: TextFormat.txt,
        originalPath: '${tmp.path}/o.txt',
        cacheDirectory: tmp.path,
        text: const TextDecoded(
          text: 'CHAPTER I.\n\nbody\n\nCHAPTER II.\n\nbody',
          encoding: TextEncoding.utf8,
          bomStripped: false,
          replacementCount: 0,
        ),
      ),
      fileSystem: fs,
      isCancelled: () => false,
    );
    expect(r, isA<TextConverted>());
    final open = await TextCacheStore(
      fs,
      tmp.path,
    ).open(currentVersion: txtConverterVersion);
    expect(open, isA<TextCacheReady>());
  });
}
