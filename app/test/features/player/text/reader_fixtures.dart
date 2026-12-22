// Fakes and sample chapters for the reader's tests and BDD steps (task 2.13).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/font_loader.dart';

/// A 1 by 1 opaque PNG.
final List<int> onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
  'hKmMIQAAAABJRU5ErkJggg==',
);

/// A text in memory whose chapters load through futures a test can hold.
final class FakeReaderSource implements ReaderTextSource {
  FakeReaderSource(this.chapters, {this.language, this.imageDirectory});

  final List<TextChapter> chapters;
  final String? language;
  final String? imageDirectory;

  /// Chapters whose load waits for [release].
  final Map<int, Completer<TextChapter?>> held = {};

  /// Chapters whose next load answers null (a failed chapter).
  final Set<int> failOnce = {};

  /// Every chapter load asked for, in order.
  final List<int> loads = [];

  void hold(int index) => held[index] = Completer<TextChapter?>();

  void release(int index) => held.remove(index)!.complete(chapters[index]);

  @override
  TextManifest get manifest => TextManifest(
    converterVersion: 1,
    language: language,
    chapters: [
      for (final c in chapters)
        TextChapterRef(id: c.id, title: c.title, blockCount: c.blocks.length),
    ],
  );

  @override
  Future<TextChapter?> loadChapter(int index) {
    loads.add(index);
    if (failOnce.remove(index)) return Future.value();
    final wait = held[index];
    if (wait != null) return wait.future;
    return Future.value(chapters[index]);
  }

  @override
  String? imageFile(String path) {
    if (!TextImageBlock.isSafePath(path)) return null;
    return '${imageDirectory ?? '/nonexistent'}/$path';
  }

  /// Index of the first block of chapter [c] among all blocks.
  int globalIndex(int c, int b) {
    var n = 0;
    for (var i = 0; i < c; i++) {
      n += chapters[i].blocks.length;
    }
    return n + b;
  }
}

extension ChapterWith on TextChapter {
  TextChapter copyWith({List<TextBlock>? blocks}) =>
      TextChapter(id: id, title: title, blocks: blocks ?? this.blocks);
}

/// A paragraph that wraps to a few lines and names itself "C2P7".
ParagraphBlock paragraph(int c, int b, {BlockLayout? layout, String? extra}) =>
    ParagraphBlock([
      TextRun(
        'C${c}P$b the quick brown fox jumps over the lazy dog while the '
        'lighthouse keeper counts the passing ships, one sentence after '
        'another, until the morning comes. ${extra ?? ''}',
      ),
    ], layout: layout ?? BlockLayout.none);

/// Chapter [c] of [blocks] plain paragraphs.
TextChapter plainChapter(int c, int blocks, {String? title}) => TextChapter(
  id: 'c$c',
  title: title ?? 'Chapter $c',
  blocks: [for (var b = 0; b < blocks; b++) paragraph(c, b)],
);

/// [count] chapters of [blocks] paragraphs each.
List<TextChapter> plainChapters(int count, int blocks) => [
  for (var c = 0; c < count; c++) plainChapter(c, blocks),
];

/// A chapter with one block of every kind, for the golden and the render test.
TextChapter everyBlockChapter({int c = 0}) => TextChapter(
  id: 'c$c',
  title: 'Every block',
  blocks: [
    const HeadingBlock(1, [TextRun('The Lighthouse')]),
    const ParagraphBlock([
      TextRun('Plain, '),
      StyledSpan(TextSpanStyle.emphasis, [TextRun('emphasis')]),
      TextRun(', '),
      StyledSpan(TextSpanStyle.strong, [TextRun('strong')]),
      TextRun(', H'),
      StyledSpan(TextSpanStyle.subscript, [TextRun('2')]),
      TextRun('O, x'),
      StyledSpan(TextSpanStyle.superscript, [TextRun('2')]),
      TextRun(' and a note'),
      NoteReferenceSpan(InternalLinkTarget('c0', 'note1'), [TextRun('1')]),
      TextRun(' with a '),
      LinkSpan(ExternalLinkTarget('https://example.org/page'), [
        TextRun('web link'),
      ]),
      TextRun('.'),
    ]),
    const HeadingBlock(2, [TextRun('A section')]),
    ParagraphBlock(const [
      TextRun(
        'A justified, indented paragraph that wraps over lines. '
        'It repeats itself so that it needs more than two lines of text in '
        'a narrow column, and the first line only carries the indent.',
      ),
    ], layout: BlockLayout(alignment: BlockAlignment.justify, indentSteps: 2)),
    const BlockQuoteBlock([
      ParagraphBlock([TextRun('A quoted line that stands apart.')]),
    ]),
    const ListBlock(
      ordered: false,
      items: [
        TextListItem([
          ParagraphBlock([TextRun('First bullet')]),
        ]),
        TextListItem([
          ParagraphBlock([TextRun('Second bullet')]),
        ]),
      ],
    ),
    const ListBlock(
      ordered: true,
      start: 3,
      items: [
        TextListItem([
          ParagraphBlock([TextRun('Third item')]),
        ]),
        TextListItem([
          ParagraphBlock([TextRun('Fourth item')]),
        ]),
      ],
    ),
    const PreformattedBlock('line one\n  line two is indented and rather long'),
    const HorizontalRuleBlock(),
    const TextImageBlock(
      path: 'img/pic.png',
      altText: 'A tiny test picture',
      width: 200,
      height: 100,
    ),
    const TableBlock([
      [
        TextTableCell([TextRun('Ship')], header: true),
        TextTableCell([TextRun('Tonnage')], header: true),
      ],
      [
        TextTableCell([TextRun('Aurora')]),
        TextTableCell([TextRun('1,200')]),
      ],
    ]),
    ParagraphBlock(const [
      TextRun('Centred closing line.'),
    ], layout: BlockLayout(alignment: BlockAlignment.center)),
    const ParagraphBlock(
      [TextRun('The note itself: a lamp is lit at dusk.')],
      anchorIds: ['note1'],
    ),
  ],
);

/// The first chapter of [linkBook]: a note reference, a broken link and a
/// web link.
TextChapter linkChapter() => TextChapter(
  id: 'c0',
  title: 'One',
  blocks: [
    const ParagraphBlock([
      TextRun('Start of the chapter with a note marker '),
      NoteReferenceSpan(InternalLinkTarget('c1', 'n1'), [TextRun('[7]')]),
      TextRun(' and a broken link '),
      LinkSpan(InternalLinkTarget('c1', 'nowhere'), [TextRun('broken one')]),
      TextRun(' and a '),
      LinkSpan(ExternalLinkTarget('https://example.org/page'), [
        TextRun('web link'),
      ]),
      TextRun('.'),
    ]),
    for (var b = 1; b < 8; b++) paragraph(0, b),
  ],
);

/// Two chapters: chapter 0 links into chapter 1, whose block 5 holds the
/// note `n1`.
List<TextChapter> linkBook() => [
  linkChapter(),
  TextChapter(
    id: 'c1',
    title: 'Two',
    blocks: [
      for (var b = 0; b < 10; b++)
        b == 5
            ? const ParagraphBlock(
                [TextRun('NOTE-SEVEN the footnote text')],
                anchorIds: ['n1'],
              )
            : paragraph(1, b),
    ],
  ),
];

/// Records launches.
final class RecordingLauncher implements ExternalLinkLauncher {
  final List<Uri> opened = [];

  @override
  Future<bool> open(Uri address) async {
    opened.add(address);
    return true;
  }
}

/// A reader on screen with every knob a test turns.
final class ReaderRig {
  ReaderRig(
    this.source, {
    ReaderAppearance appearance = const ReaderAppearance(
      typeface: ReaderTypeface.sans,
    ),
    this.size = const Size(360, 640),
    this.textScale = 1,
    this.start = TextLocation.start,
    this.dark = true,
  }) : appearance = ValueNotifier(appearance);

  final FakeReaderSource source;
  final ValueNotifier<ReaderAppearance> appearance;
  final Size size;
  final double textScale;
  final bool dark;
  TextLocation start;
  final controller = ReaderController();
  final launcher = RecordingLauncher();
  final List<TextLocation> reported = [];
  final List<int> chapterChanges = [];
  final List<TextLocation> hearing = [];
  final List<TextLocation> listening = [];

  Future<void> pump(WidgetTester tester) async {
    await ensureGolpoFonts();
    // Loading fonts schedules a relayout frame; let it run before the tree
    // is built so it is not left over when the test ends.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ValueListenableBuilder<ReaderAppearance>(
            valueListenable: appearance,
            builder: (context, a, _) => ReaderView(
              source: source,
              appearance: a,
              launcher: launcher,
              controller: controller,
              initialLocation: start,
              onLocationChanged: reported.add,
              onChapterChanged: chapterChanges.add,
              onHearingThis: hearing.add,
              onListenFromHere: listening.add,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// Lets loads, the landing and the residency pass finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Scrolls by [dy] (negative moves forward), then settles.
  Future<void> scrollBy(WidgetTester tester, double dy) async {
    await tester.drag(
      find.byType(CustomScrollView),
      Offset(0, dy),
      warnIfMissed: false,
    );
    await settle(tester);
  }

  /// The rectangle of the row of global block [g], or null if not built.
  Rect? rowRect(WidgetTester tester, int g) {
    final f = find.byKey(readerBlockKey(g));
    if (f.evaluate().isEmpty) return null;
    return tester.getRect(f);
  }

  /// Global top of the block the controller says is at the top.
  double? topBlockY(WidgetTester tester) {
    final loc = controller.location;
    if (loc == null) return null;
    return rowRect(
      tester,
      source.globalIndex(loc.chapterIndex, loc.blockIndex),
    )?.top;
  }

  /// All rendered paragraphs of the screen with their global rectangles.
  List<Rect> textRects(WidgetTester tester) {
    final rects = <Rect>[];
    for (final e in find.byType(RichText).evaluate()) {
      final box = e.renderObject;
      if (box is RenderParagraph && box.attached && box.hasSize) {
        rects.add(box.localToGlobal(Offset.zero) & box.size);
      }
    }
    return rects;
  }
}

/// Settles the frame scheduler between async hops of real IO.
Future<void> realIo(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// A temporary folder holding `img/pic.png`.
Future<String> imageFolder(WidgetTester tester) async {
  final dir = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('reader_images'),
  ))!;
  await tester.runAsync(() async {
    await Directory('${dir.path}/img').create();
    await File('${dir.path}/img/pic.png').writeAsBytes(onePixelPng);
  });
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir.path;
}
