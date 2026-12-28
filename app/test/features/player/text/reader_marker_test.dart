// The shape of the margin marker beside every kind of block (locate-by-
// listening task 6.7): a bar from the top of the block's content, clear of the
// letters and of the line of a block quote, in either writing direction.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/reader_marker_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_blocks.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'reader_fixtures.dart';

const _words =
    'the lamp was lit at dusk and the keeper counted the ships that passed '
    'until the morning came and the sea was still';

final _blocks = <(String, TextBlock)>[
  ('one line', const ParagraphBlock([TextRun('Yes.')])),
  (
    'heading',
    const HeadingBlock(2, [TextRun('The keeper of the light and his lamp')]),
  ),
  (
    'indented paragraph',
    ParagraphBlock([
      const TextRun(_words),
    ], layout: BlockLayout(indentSteps: 2)),
  ),
  (
    'quote',
    const BlockQuoteBlock([
      ParagraphBlock([TextRun(_words)]),
      ParagraphBlock([TextRun(_words)]),
    ]),
  ),
  (
    'list',
    const ListBlock(
      ordered: true,
      start: 9,
      items: [
        TextListItem([
          ParagraphBlock([TextRun(_words)]),
        ]),
        TextListItem([
          ParagraphBlock([TextRun('And the last one.')]),
        ]),
      ],
    ),
  ),
  ('rule', const HorizontalRuleBlock()),
  (
    'image',
    const TextImageBlock(
      path: 'no.png',
      altText: 'A lamp',
      width: 200,
      height: 100,
    ),
  ),
];

/// A reader with the marker [fraction] down block [at] of [_blocks].
Future<ReaderRig> _open(
  WidgetTester tester,
  int at, {
  double fraction = 0.6,
  bool rtl = false,
  bool dark = true,
  double textScale = 1,
  int first = 0,
}) async {
  final rig = ReaderRig(
    FakeReaderSource([
      TextChapter(
        id: 'c0',
        title: 'One',
        blocks: [
          for (final (_, block) in _blocks.skip(first)) block,
          for (var b = 0; b < 20; b++) paragraph(0, b),
        ],
      ),
    ], language: rtl ? 'ar' : 'en'),
    dark: dark,
    textScale: textScale,
  );
  await rig.pump(tester);
  rig.controller.setMarker(
    ReaderMarker(chapter: 0, block: at - first, fraction: fraction),
  );
  await tester.pump();
  return rig;
}

void main() {
  for (final rtl in [false, true]) {
    for (final (at, (name, _)) in _blocks.indexed) {
      testWidgets('beside a $name${rtl ? ', right to left' : ''}', (
        tester,
      ) async {
        await _open(tester, at, rtl: rtl, first: at);
        final layer = find.byKey(readerMarkerKey);
        final row = tester.getRect(layer);
        final painter =
            tester.widget<CustomPaint>(layer).painter! as ReaderMarkerPainter;
        final bar = painter.markRect(row.size).shift(row.topLeft);
        final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
        final view = find.byType(ReaderBlockView).first;
        final content = tester.getRect(view);
        // In the gutter, clear of everything beside it.
        expect(bar.left - gutter.left, 5);
        expect(gutter.right - bar.right, 5);
        expect(
          rtl ? content.right <= gutter.left : content.left >= gutter.right,
          isTrue,
        );
        expect(bar.top, closeTo(content.top, 0.01));
        expect(bar.height, greaterThanOrEqualTo(readerMarkerMinLength));
        expect(
          bar.bottom,
          closeTo(bar.top + readerMarkerEnd(0.6, content.height), 0.01),
        );
        if (content.height > readerMarkerMinLength) {
          expect(bar.bottom, lessThan(content.bottom));
        }
      });
    }
  }

  testWidgets('starts below the gap above the block, and the reader brings its '
      'end to where it is asked', (tester) async {
    final rig = await _open(tester, 3);
    final layer = find.byKey(readerMarkerKey);
    Rect bar() {
      final row = tester.getRect(layer);
      final painter =
          tester.widget<CustomPaint>(layer).painter! as ReaderMarkerPainter;
      return painter.markRect(row.size).shift(row.topLeft);
    }

    final quote = tester.getRect(
      find
          .descendant(
            of: find.byKey(readerBlockKey(3)),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(bar().top, closeTo(quote.top, 0.01));
    expect(bar().top, greaterThan(tester.getRect(layer).top));
    await rig.controller.placeAt(
      chapter: 0,
      block: 5 + 10,
      fraction: 0.5,
      anchor: 0.3,
      animated: false,
    );
    await rig.settle(tester);
    rig.controller.setMarker(
      const ReaderMarker(chapter: 0, block: 15, fraction: 0.5),
    );
    await tester.pump();
    expect(bar().bottom, closeTo(0.3 * 640, 1));
    expect(
      rig.controller.viewportFacts(0, 15, 0.5).markerFraction,
      closeTo(bar().bottom / 640, 0.001),
    );
  });

  for (final dark in [true, false]) {
    testWidgets('keeps 3 to 1 against the ${dark ? 'dark' : 'light'} page', (
      tester,
    ) async {
      await _open(tester, 1, dark: dark);
      final painter =
          tester.widget<CustomPaint>(find.byKey(readerMarkerKey)).painter!
              as ReaderMarkerPainter;
      final page = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(ReaderView),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(
        contrastRatio(painter.color, page.color),
        greaterThanOrEqualTo(readerMarkerMinContrast),
      );
    });
  }

  group('goldens', () {
    for (final (name, at, rtl, dark, scale) in [
      ('quote_dark', 3, false, true, 1.0),
      ('quote_rtl_light', 3, true, false, 1.0),
      ('heading_light', 1, false, false, 1.0),
      ('list_text_200_dark', 4, false, true, 2.0),
      ('one_line_dark', 0, false, true, 1.0),
    ]) {
      testWidgets('golden: $name', (tester) async {
        await _open(
          tester,
          at,
          rtl: rtl,
          dark: dark,
          textScale: scale,
          first: at == 4 ? 4 : 0,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/reader_marker_$name.png'),
        );
      }, tags: ['golden']);
    }
  });
}
