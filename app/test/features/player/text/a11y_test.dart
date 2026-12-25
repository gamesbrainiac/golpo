// Accessibility pass for the reader (task TXT-218 of add-companion-texts):
// reading order, heading roles and levels, image labels ("Illustration" and
// its position when the book gives no alternative text), links and paragraph
// actions reachable by a screen reader without a gesture, one polite chapter
// announcement per change, target sizes and 200% text on a 320 point phone and
// a landscape tablet in both themes.
//
// Minimum targets: the follow indicator and the "Listen from this chapter"
// strip are 48 pt (owner decision of 2026-12-23); every other reader control
// is held to Flutter's androidTapTargetGuideline (48 pt) as well, which is
// above the spec's 44 pt floor.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chrome_harness.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

/// A chapter with headings, a link, an image with alt text and one without.
List<TextChapter> _book(String imageDir) => [
  TextChapter(
    id: 'c0',
    title: 'The Harbour',
    blocks: [
      const HeadingBlock(1, [TextRun('Part One')]),
      const ParagraphBlock([
        TextRun('Opening words with a '),
        LinkSpan(ExternalLinkTarget('https://example.org/page'), [
          TextRun('web link'),
        ]),
        TextRun(' inside.'),
      ]),
      const TextImageBlock(
        path: 'img/a.png',
        altText: 'A lighthouse at dusk',
        width: 200,
        height: 100,
      ),
      const HeadingBlock(2, [TextRun('A section')]),
      const TextImageBlock(
        path: 'img/b.png',
        altText: '  ',
        width: 200,
        height: 100,
      ),
      paragraph(0, 4),
    ],
  ),
  plainChapter(1, 6, title: 'The Letter'),
  plainChapter(2, 6, title: 'The Storm'),
];

Iterable<SemanticsNode> _nodes(WidgetTester tester) =>
    collectAllSemanticsNodesFrom(
      tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!,
    );

List<SemanticsData> _data(WidgetTester tester) => [
  for (final n in _nodes(tester)) n.getSemanticsData(),
];

int _indexOf(List<SemanticsData> data, bool Function(SemanticsData) test) =>
    data.indexWhere(test);

bool _says(SemanticsData d, String text) =>
    d.label.contains(text) || d.value.contains(text);

Future<ChromeRig> _open(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  double scale = 1,
  bool dark = true,
}) async {
  final dir = Directory.systemTemp.createTempSync('golpo-a11y');
  addTearDown(() => dir.deleteSync(recursive: true));
  Directory('${dir.path}/img').createSync();
  for (final f in ['a', 'b']) {
    File('${dir.path}/img/$f.png').writeAsBytesSync(onePixelPng);
  }
  final rig = ChromeRig(
    FakeReaderSource(_book(dir.path), imageDirectory: dir.path),
    size: size,
    textScale: scale,
    dark: dark,
  );
  await rig.pump(tester);
  return rig;
}

void main() {
  setUpAll(ensureGolpoFonts);

  testWidgets('headings are headings, at the level the model knows', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final data = _data(tester);
    final title = data.firstWhere((d) => _says(d, 'The Harbour'));
    expect(title.flagsCollection.isHeader, isTrue, reason: 'chapter title');
    final one = data.firstWhere((d) => _says(d, 'Part One'));
    expect(one.flagsCollection.isHeader, isTrue);
    expect(one.headingLevel, 1);
    final two = data.firstWhere((d) => _says(d, 'A section'));
    expect(two.flagsCollection.isHeader, isTrue);
    expect(two.headingLevel, 2);
    final plain = data.firstWhere((d) => _says(d, 'Opening words'));
    expect(plain.flagsCollection.isHeader, isFalse);
    handle.dispose();
  });

  testWidgets('reading order follows the screen; decoration is silent', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final data = _data(tester);
    final order = [
      _indexOf(data, (d) => _says(d, 'The Harbour')),
      _indexOf(data, (d) => d.tooltip == 'Contents' || d.label == 'Contents'),
      _indexOf(
        data,
        (d) => d.tooltip == 'Appearance' || d.label == 'Appearance',
      ),
      _indexOf(data, (d) => _says(d, 'Part One')),
      _indexOf(data, (d) => _says(d, 'Opening words')),
      _indexOf(data, (d) => _says(d, 'A lighthouse at dusk')),
      _indexOf(data, (d) => _says(d, 'A section')),
      _indexOf(data, (d) => _says(d, 'Illustration')),
    ];
    expect(order.every((i) => i >= 0), isTrue, reason: '$order');
    expect([...order]..sort(), order, reason: 'strictly in reading order');
    // Nothing is said for the gutter marker or a rule.
    expect(
      data.where((d) => d.label.toLowerCase().contains('marker')),
      isEmpty,
    );
    handle.dispose();
  });

  testWidgets('images: alt text, else "Illustration" with its position', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final data = _data(tester);
    final alt = data.firstWhere((d) => _says(d, 'A lighthouse at dusk'));
    expect(alt.flagsCollection.isImage, isTrue);
    expect(alt.label, 'A lighthouse at dusk');
    final plain = data.firstWhere((d) => d.label.startsWith('Illustration'));
    expect(plain.flagsCollection.isImage, isTrue);
    expect(plain.label, 'Illustration 2 of 2');
    handle.dispose();
  });

  testWidgets('a link is a link a screen reader can activate', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _open(tester);
    final link = _data(tester).firstWhere((d) => d.label == 'web link');
    expect(link.flagsCollection.isLink, isTrue);
    expect(link.hasAction(SemanticsAction.tap), isTrue);
    expect(rig.launcher.opened, isEmpty);
    handle.dispose();
  });

  testWidgets('paragraph actions are a custom action, not only a tap', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final node = _nodes(tester)
        .firstWhere((n) => n.getSemanticsData().label.contains('C0P4'));
    final ids = node.getSemanticsData().customSemanticsActionIds ?? const [];
    final labels = [
      for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
    ];
    // On the paragraph's own labelled node. (A paragraph with links keeps
    // the action on its container, because Flutter cannot merge link nodes.)
    expect(labels, contains(paragraphActionsSemanticLabel));
    // Using it opens the sheet.
    tester.binding.pipelineOwner.semanticsOwner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction.getAction(ids.first)!,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ParagraphActionsSheet), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a chapter change is announced once, politely', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _open(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(rig.said, isEmpty);
    await rig.controller!.jumpTo(const TextLocation(chapterIndex: 1));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(rig.said, ['Chapter 2, The Letter']);
    // Scrolling inside the chapter and rebuilding say nothing more.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -80));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(rig.said, hasLength(1));
    await rig.controller!.jumpTo(const TextLocation(chapterIndex: 2));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(rig.said, ['Chapter 2, The Letter', 'Chapter 3, The Storm']);
    handle.dispose();
  });

  testWidgets('a right-to-left text keeps its order and direction', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final rig = ChromeRig(
      FakeReaderSource([
        TextChapter(
          id: 'c0',
          title: 'Arabic',
          blocks: const [
            HeadingBlock(1, [TextRun('الفصل الأول')]),
            ParagraphBlock([TextRun('مرحبا بالعالم')]),
            ParagraphBlock([TextRun('فقرة ثانية')]),
          ],
        ),
      ], language: 'ar'),
    );
    await rig.pump(tester);
    final data = _data(tester);
    final order = [
      _indexOf(data, (d) => _says(d, 'الفصل الأول')),
      _indexOf(data, (d) => _says(d, 'مرحبا')),
      _indexOf(data, (d) => _says(d, 'فقرة ثانية')),
    ];
    expect(order.every((i) => i >= 0), isTrue, reason: '$order');
    expect([...order]..sort(), order);
    expect(data[order[0]].flagsCollection.isHeader, isTrue);
    expect(data[order[1]].textDirection, TextDirection.rtl);
    handle.dispose();
  });

  for (final (name, size, scale) in const [
    ('320 pt phone', Size(320, 640), 1.0),
    ('320 pt phone at 200%', Size(320, 640), 2.0),
    ('landscape tablet', Size(1024, 768), 1.0),
    ('landscape tablet at 200%', Size(1024, 768), 2.0),
  ]) {
    for (final dark in [true, false]) {
      testWidgets('targets and contrast: $name ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _open(tester, size: size, scale: scale, dark: dark);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(find.byKey(readerContentsButtonKey), findsOneWidget);
        expect(find.byKey(readerAppearanceButtonKey), findsOneWidget);
        handle.dispose();
      });
    }
  }
}
