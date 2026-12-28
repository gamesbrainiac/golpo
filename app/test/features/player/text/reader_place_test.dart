// Nothing is drawn beside any kind of block (locate-by-listening task 6.8,
// which took away the bar of 6.7): the gutter stays an empty strip in either
// writing direction, and the reader still brings the estimated place of a
// block to where it is asked.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/reader_place_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_blocks.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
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

/// A reader with the estimated place [fraction] down block [at] of [_blocks].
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
      testWidgets(
        'draws nothing beside a $name${rtl ? ', right to left' : ''}',
        (tester) async {
          await _open(tester, at, rtl: rtl, first: at);
          final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
          final content = tester.getRect(find.byType(ReaderBlockView).first);
          expect(gutter.width, readerGutterWidth);
          expect(
            find.descendant(
              of: find.byKey(readerGutterKey(0)),
              matching: find.byType(Widget),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(readerBlockKey(0)),
              matching: find.byType(CustomPaint),
            ),
            findsNothing,
          );
          // The text keeps clear of the gutter on its side.
          expect(
            rtl ? content.right <= gutter.left : content.left >= gutter.right,
            isTrue,
          );
        },
      );
    }
  }

  test(
    'the place is at least a short way into the block and at most its end',
    () {
      expect(readerPlaceEnd(0, 100), readerPlaceMinLength);
      expect(readerPlaceEnd(1, 100), 100);
      expect(readerPlaceEnd(0.5, 100), readerPlaceMinLength + 44);
      expect(readerPlaceEnd(2, 100), 100);
      expect(readerPlaceEnd(1, 5), readerPlaceMinLength);
    },
  );

  testWidgets('the reader brings the place of a block to where it is asked', (
    tester,
  ) async {
    final rig = await _open(tester, 3);
    await rig.controller.placeAt(
      chapter: 0,
      block: 5 + 10,
      fraction: 0.5,
      anchor: 0.3,
      animated: false,
    );
    await rig.settle(tester);
    expect(
      rig.controller.viewportFacts(0, 15, 0.5).markerFraction,
      closeTo(0.3, 0.002),
    );
  });

  group('goldens', () {
    for (final (name, at, rtl, dark, scale) in [
      ('quote_dark', 3, false, true, 1.0),
      ('quote_rtl_light', 3, true, false, 1.0),
    ]) {
      testWidgets('golden: $name', (tester) async {
        await _open(tester, at, rtl: rtl, dark: dark, textScale: scale);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/reader_place_$name.png'),
        );
      }, tags: ['golden']);
    }
  });
}
