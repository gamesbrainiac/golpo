// The marked text in the reader (locate-by-listening task 6.10): what is
// painted, how long, and that nothing else changes for it. When it is marked
// is in listening/highlight_test.dart.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/reader_highlight_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/reader_highlight_checks.dart';
import 'reader_fixtures.dart';

const _link = LinkSpan(ExternalLinkTarget('https://example.org/page'), [
  TextRun('the harbour register'),
]);

/// Name, block, a word in it (1-based) and the sentence that holds it.
final _blocks = <(String, TextBlock, int, String)>[
  (
    'paragraph',
    const ParagraphBlock([
      TextRun('The lamp was lit at dusk. The keeper wrote it down in '),
      _link,
      TextRun(', as he had done '),
      StyledSpan(TextSpanStyle.strong, [TextRun('every')]),
      TextRun(' evening'),
      NoteReferenceSpan(InternalLinkTarget('c0', 'n'), [TextRun('3')]),
      TextRun(' for years. Then he slept.'),
    ]),
    12,
    'The keeper wrote it down in the harbour register, as he had done every '
        'evening3 for years.',
  ),
  (
    'indented paragraph',
    ParagraphBlock([
      const TextRun('It was dark. Nobody came that night. He waited.'),
    ], layout: BlockLayout(indentSteps: 2, alignment: BlockAlignment.justify)),
    5,
    'Nobody came that night.',
  ),
  (
    'heading',
    const HeadingBlock(1, [TextRun('The Keeper. His Lamp and the Sea')]),
    4,
    'His Lamp and the Sea',
  ),
  (
    'quote',
    const BlockQuoteBlock([
      ParagraphBlock([TextRun('A light is a promise.')]),
      ParagraphBlock([TextRun('Keep it. Or do not make it.')]),
    ]),
    9,
    'Or do not make it.',
  ),
  (
    'list',
    const ListBlock(
      ordered: true,
      start: 9,
      items: [
        TextListItem([
          ParagraphBlock([TextRun('Oil for the lamp')]),
        ]),
        TextListItem([
          ParagraphBlock([TextRun('Bread')]),
          ParagraphBlock([TextRun('Fresh water. Two barrels of it.')]),
        ]),
      ],
    ),
    9,
    'Two barrels of it.',
  ),
  (
    'preformatted text',
    const PreformattedBlock('dusk  18:04\nThe lamp is lit. All well.'),
    4,
    'dusk  18:04\nThe lamp is lit.',
  ),
  (
    'table',
    const TableBlock([
      [
        TextTableCell([TextRun('Ship')], header: true),
        TextTableCell([TextRun('Fate')], header: true),
      ],
      [
        TextTableCell([TextRun('Aurora')]),
        TextTableCell([TextRun('She sank. Nobody died.')]),
      ],
    ]),
    6,
    'Nobody died.',
  ),
];

/// A reader whose first block is [block].
Future<ReaderRig> _open(
  WidgetTester tester,
  TextBlock block, {
  bool dark = true,
  double textScale = 1,
  bool rtl = false,
}) async {
  final rig = ReaderRig(
    FakeReaderSource([
      TextChapter(
        id: 'c0',
        title: 'One',
        blocks: [block, for (var b = 1; b < 30; b++) paragraph(0, b)],
      ),
    ], language: rtl ? 'ar' : 'en'),
    dark: dark,
    textScale: textScale,
  );
  await rig.pump(tester);
  return rig;
}

ReaderHighlightTarget _at(int word, {int block = 0, bool sentence = true}) =>
    ReaderHighlightTarget(
      chapter: 0,
      block: block,
      word: word,
      sentence: sentence,
    );

Future<void> _appear(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(readerHighlightFade);
}

void main() {
  for (final (scale, rtl) in [(1.0, false), (2.0, false), (1.0, true)]) {
    for (final (name, block, word, sentence) in _blocks) {
      testWidgets('marks the sentence in a $name, text at $scale'
          '${rtl ? ', right to left' : ''}, and nothing moves', (tester) async {
        final rig = await _open(tester, block, textScale: scale, rtl: rtl);
        List<Rect> texts() => [
          for (final e in find.byType(RichText).evaluate())
            tester.getRect(find.byElementPredicate((x) => identical(x, e))),
        ];
        final before = texts();
        expect(markedText(tester), isNull);
        expect(rig.controller.highlight(_at(word)), isTrue);
        await _appear(tester);
        expect(markedText(tester), sentence);
        expect(texts(), before);
        final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
        final page = tester.getRect(find.byType(CustomScrollView));
        final lines = markedLines(tester);
        expect(lines, isNotEmpty);
        for (final line in lines) {
          expect(line.overlaps(gutter), isFalse);
          // Wide text scrolls sideways in its own box, which clips the mark.
          if (block is! PreformattedBlock && block is! TableBlock) {
            expect(line.left, greaterThanOrEqualTo(page.left));
          }
          expect(line.width, greaterThan(0));
        }
      });
    }
  }

  testWidgets('a whole paragraph, and all of a block without such a word', (
    tester,
  ) async {
    final (_, quote, _, _) = _blocks[3];
    final rig = await _open(tester, quote);
    expect(rig.controller.highlight(_at(9, sentence: false)), isTrue);
    await _appear(tester);
    expect(markedText(tester), 'Keep it. Or do not make it.');
    expect(rig.controller.highlight(_at(99)), isTrue);
    await _appear(tester);
    expect(
      markedText(tester),
      'A light is a promise.\nKeep it. Or do not make it.',
    );
  });

  testWidgets('fades in, stays 3 seconds, fades out', (tester) async {
    final rig = await _open(tester, _blocks.first.$2);
    rig.controller.highlight(_at(12));
    await tester.pump();
    await tester.pump(readerHighlightFade ~/ 2);
    expect(markStrength(tester), inExclusiveRange(0.2, 0.8));
    await tester.pump(readerHighlightFade ~/ 2);
    expect(markStrength(tester), 1);
    await tester.pump(readerHighlightTime - readerHighlightFade * 1.5);
    expect(markStrength(tester), 1);
    await tester.pump(readerHighlightFade ~/ 2);
    await tester.pump(readerHighlightFade ~/ 2);
    expect(markStrength(tester), inExclusiveRange(0.2, 0.8));
    await tester.pump(readerHighlightFade);
    expect(markedText(tester), isNull);
    expect(rig.controller.highlightListenable.value, isNull);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion: there at once, gone at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final rig = await _open(tester, _blocks.first.$2);
    rig.controller.highlight(_at(12));
    await tester.pump();
    expect(markStrength(tester), 1);
    await tester.pump(readerHighlightTime - const Duration(milliseconds: 1));
    expect(markStrength(tester), 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(markedText(tester), isNull);
  });

  testWidgets('a second one starts anew, also while the first one goes', (
    tester,
  ) async {
    final rig = await _open(tester, _blocks.first.$2);
    for (final after in [
      const Duration(seconds: 2),
      readerHighlightTime + readerHighlightFade ~/ 2,
    ]) {
      rig.controller.highlight(_at(1));
      await tester.pump();
      await tester.pump(after);
      rig.controller.highlight(_at(12));
      await _appear(tester);
      expect(markedText(tester), startsWith('The keeper'));
      await tester.pump(const Duration(milliseconds: 2700));
      expect(markStrength(tester), 1);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(readerHighlightFade);
      expect(markedText(tester), isNull);
    }
  });

  testWidgets('is brought onto the page from just outside it, and not marked '
      'when it is far away or not there', (tester) async {
    final rig = await _open(tester, _blocks.first.$2);
    final page = tester.getRect(find.byType(CustomScrollView));
    expect(rig.controller.highlight(_at(1, block: 29)), isFalse);
    expect(rig.controller.highlight(_at(1, block: 99)), isFalse);
    expect(rig.controller.highlightListenable.value, isNull);
    // The first line is just above the page.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
    await rig.settle(tester);
    expect(
      tester.getRect(find.byKey(readerBlockKey(0))).top,
      lessThan(page.top),
    );
    expect(rig.controller.highlight(_at(1)), isTrue);
    await tester.pump();
    expect(markedText(tester), isNull, reason: 'not before it is there');
    await rig.settle(tester);
    await rig.settle(tester);
    for (final line in markedLines(tester)) {
      expect(page.contains(line.topLeft), isTrue);
      expect(page.contains(line.bottomRight - const Offset(1, 1)), isTrue);
    }
  });

  testWidgets('the text is not built or laid out again, and only its row is '
      'painted again', (tester) async {
    final rig = await _open(tester, _blocks.first.$2);
    final built = <Widget>[];
    final painted = <RenderParagraph>{};
    debugOnRebuildDirtyWidget = (e, _) => built.add(e.widget);
    debugOnProfilePaint = (o) {
      if (o is RenderParagraph) painted.add(o);
    };
    try {
      rig.controller.highlight(_at(12));
      final paragraphs = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .toList();
      for (var i = 0; i < 40; i++) {
        expect(paragraphs.any((p) => p.debugNeedsLayout), isFalse);
        await tester.pump(const Duration(milliseconds: 100));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
      debugOnProfilePaint = null;
    }
    expect(built, isEmpty);
    expect(painted, hasLength(1));
    expect(markedText(tester), isNull);
  });

  testWidgets('says nothing and changes nothing for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final rig = await _open(tester, _blocks.first.$2);
    String tree() {
      final out = StringBuffer();
      bool visit(SemanticsNode node) {
        out.writeln('${node.id} ${node.rect} ${node.getSemanticsData()}');
        node.visitChildren(visit);
        return true;
      }

      visit(tester.getSemantics(find.byType(CustomScrollView)));
      return out.toString();
    }

    final before = tree();
    tester.takeAnnouncements();
    rig.controller.highlight(_at(12));
    await _appear(tester);
    expect(markedText(tester), isNotNull);
    expect(tree(), before);
    expect(tester.takeAnnouncements(), isEmpty);
    handle.dispose();
  });

  testWidgets('selecting text works while it is marked', (tester) async {
    final rig = await _open(tester, _blocks[3].$2);
    rig.controller.highlight(_at(9));
    await _appear(tester);
    await tester.longPressAt(markedLines(tester).first.center);
    await tester.pump();
    expect(
      tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .where((p) => p.selections.any((s) => !s.isCollapsed)),
      hasLength(1),
    );
    expect(markedText(tester), 'Or do not make it.');
    // The selected words are told from the marked ones by more than handles.
    final styles = ReaderTextStyles.resolve(
      const ReaderAppearance(),
      GolpoPalette.dark,
    );
    expect(
      Color.alphaBlend(styles.highlight, styles.background),
      isNot(styles.selectionBackground),
    );
  });

  test('every letter keeps 4.5 to 1 on the mark, in every theme', () {
    for (final palette in [GolpoPalette.dark, GolpoPalette.light]) {
      final styles = ReaderTextStyles.resolve(
        const ReaderAppearance(),
        palette,
      );
      for (final MapEntry(:key, :value) in styles.all.entries) {
        final page = key == 'preformatted'
            ? styles.selectionBackground
            : styles.background;
        final mark = Color.alphaBlend(styles.highlight, page);
        expect(
          contrastRatio(value.color!, mark),
          greaterThanOrEqualTo(readerMinContrast),
          reason: key,
        );
        // And it can be seen.
        expect(contrastRatio(mark, page), greaterThan(1.1), reason: key);
      }
    }
  });

  for (final (dark, scale) in [
    (true, 1.0),
    (false, 1.0),
    (true, 2.0),
    (false, 2.0),
  ]) {
    final look = '${dark ? 'dark' : 'light'}${scale == 2 ? '_text_200' : ''}';
    testWidgets('golden: a sentence, $look', (tester) async {
      final rig = await _open(
        tester,
        _blocks.first.$2,
        dark: dark,
        textScale: scale,
      );
      rig.controller.highlight(_at(12));
      await _appear(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/reader_highlight_$look.png'),
      );
    }, tags: ['golden']);
  }

  for (final (index, dark) in [(2, false), (3, true), (4, false), (5, true)]) {
    final (name, block, word, _) = _blocks[index];
    testWidgets('golden: in a $name', (tester) async {
      final rig = await _open(tester, block, dark: dark);
      rig.controller.highlight(_at(word));
      await _appear(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'goldens/reader_highlight_${name.split(' ').first}_'
          '${dark ? 'dark' : 'light'}.png',
        ),
      );
    }, tags: ['golden']);
  }
}
