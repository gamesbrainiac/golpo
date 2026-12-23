// The Text tab at different window sizes (task 2.17): shared by
// layout_test.dart and the BDD steps of the landscape, tablet and large-text
// scenarios. Builds on the player-text harness (the real player, a fake text).
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';
import '../theme/font_loader.dart';
import 'device_fixtures.dart';
import 'player_text_harness.dart';

/// Four chapters of thirty paragraphs; each paragraph is six sentences named
/// "C1P12S3" (chapter 1, paragraph 12, sentence 3), 56 characters each.
List<TextChapter> layoutChapters() => [
  for (var c = 0; c < 4; c++)
    TextChapter(
      id: 'c$c',
      title: 'Title $c',
      blocks: [
        for (var b = 0; b < 30; b++)
          ParagraphBlock([
            TextRun(
              [
                for (var s = 1; s <= 6; s++)
                  'C${c}P${b}S$s the lighthouse keeper counts the passing '
                      'ships.',
              ].join(' '),
            ),
          ], layout: BlockLayout.none),
      ],
    ),
];

/// Where the layout tests open the text: chapter 1, paragraph 12, inside
/// sentence 3.
const layoutStart = TextLocation(
  chapterIndex: 1,
  blockIndex: 12,
  charOffset: 130,
);

/// The longest line the reader may set, in characters (spec: about 70).
const layoutMaxLineChars = 70;

/// What the layout scenario of the running test noted.
class LayoutScenario {
  /// The window the player was opened at.
  Size? size;

  /// The place the text was at before the window changed.
  TextLocation? before;
}

LayoutScenario? _scenario;

LayoutScenario get layoutScenario {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= LayoutScenario();
}

/// The reader on screen.
ReaderController readerController(WidgetTester tester) =>
    tester.widget<ReaderView>(find.byType(ReaderView)).controller!;

/// The place at the top of the reader.
TextLocation readerTop(WidgetTester tester) =>
    readerController(tester).location!;

/// Puts the test window at [size] (and [scale]) without opening anything.
void setWindow(
  WidgetTester tester,
  Size size, {
  double scale = 1,
  bool cutout = false,
  bool dark = true,
}) {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  useDevice(
    tester,
    phone,
    size: size,
    textScale: scale,
    landscape: size.width > size.height,
    cutout: cutout,
  );
  layoutScenario.size = size;
}

/// Opens the player with the four-chapter text, resting at [at], on Cover.
Future<void> openPlayerOnLongText(
  WidgetTester tester, {
  TextLocation at = layoutStart,
}) async {
  // Real glyph widths: a layout is only as true as the text in it.
  await ensureGolpoFonts();
  playerTextScenario
    ..source = FakeReaderSource(layoutChapters())
    ..positions.restoredAt = at;
  await openPlayerWithText(tester);
}

/// Opens the player on the Text tab at [size].
Future<void> openTextTabAt(
  WidgetTester tester,
  Size size, {
  double scale = 1,
  bool dark = true,
  bool cutout = false,
  TextLocation at = layoutStart,
}) async {
  setWindow(tester, size, scale: scale, dark: dark, cutout: cutout);
  await openPlayerOnLongText(tester, at: at);
  await tapTab(tester, playerTabTextKey);
  await settleText(tester);
}

/// Changes the window (and optionally the text scale) under the running app
/// and lets it settle.
Future<void> resizeWindow(
  WidgetTester tester,
  Size size, {
  double? scale,
}) async {
  device
    ..sizeOverride = size
    ..landscape = size.width > size.height
    ..textScale = scale ?? device.textScale;
  applyDevice(tester);
  layoutScenario.size = size;
  await settleText(tester);
}

/// The place [anchor] must still be on the top line of: same block, and the
/// line starts at or before it and no more than a line before it.
void expectTopHolds(WidgetTester tester, TextLocation anchor, String reason) {
  expectAnchorOnTopLine(tester, anchor, reason);
  final top = readerTop(tester);
  expect(top.chapterIndex, anchor.chapterIndex, reason: reason);
  expect(top.blockIndex, anchor.blockIndex, reason: reason);
  expect(top.charOffset, lessThanOrEqualTo(anchor.charOffset), reason: reason);
  expect(
    anchor.charOffset - top.charOffset,
    lessThan(layoutMaxLineChars + 10),
    reason: '$reason: the anchor is on the top line',
  );
}

/// The line holding [anchor] is the first line of the reader: the anchor is
/// not above the top of the view and its line starts less than one line below
/// it. Exact where [expectTopHolds] is not: it works for any paragraph length.
/// Needs paragraphs that start with `C{chapter}P{block}S1`.
void expectAnchorOnTopLine(
  WidgetTester tester,
  TextLocation anchor,
  String reason,
) {
  final top = readerTop(tester);
  expect(top.chapterIndex, anchor.chapterIndex, reason: reason);
  expect(top.blockIndex, anchor.blockIndex, reason: reason);
  final paragraph = paragraphNamed(
    tester,
    'C${anchor.chapterIndex}P${anchor.blockIndex}S1',
  );
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(
          baseOffset: anchor.charOffset,
          extentOffset: anchor.charOffset + 1,
        ),
      )
      .first;
  final viewTop = tester.getTopLeft(find.byType(CustomScrollView).first).dy;
  final lineTop = paragraph.localToGlobal(Offset(0, box.top)).dy - viewTop;
  final lineHeight = box.bottom - box.top;
  expect(lineTop, greaterThan(-1), reason: '$reason: not above the top');
  expect(lineTop, lessThan(lineHeight), reason: '$reason: on the top line');
}

/// The characters of the first line of the paragraph [tag] names.
int firstLineChars(WidgetTester tester, String tag) {
  final paragraph = paragraphNamed(tester, tag);
  return paragraph
      .getPositionForOffset(Offset(paragraph.size.width - 0.5, 4))
      .offset;
}

/// The reader's paragraph that contains [tag].
RenderParagraph paragraphNamed(WidgetTester tester, String tag) =>
    tester.renderObject<RenderParagraph>(
      find
          .descendant(
            of: find.byType(ReaderView),
            matching: find.textContaining(tag, findRichText: true),
          )
          .first,
    );

/// The paragraph [tag] as a rectangle on screen.
Rect paragraphRect(WidgetTester tester, String tag) {
  final paragraph = paragraphNamed(tester, tag);
  return paragraph.localToGlobal(Offset.zero) & paragraph.size;
}
