// The reader widget (task 2.13): block rendering, residency of chapters,
// links, Back, the external link confirmation, position, accessibility and
// large chapters.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_blocks.dart';
import 'package:golpo/features/player/text/reader/reader_host.dart';
import 'package:golpo/features/player/text/reader/reader_layout.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/player_text_layout_harness.dart' show layoutChapters;
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

Finder _para(String token) => find.textContaining(token, findRichText: true);

void main() {
  setUpAll(ensureGolpoFonts);

  group('layout rules', () {
    test('insets are steps of the unit and capped at 40 percent', () {
      final plain = BlockLayout(marginStartSteps: 2, marginEndSteps: 1);
      expect(
        resolveInsets(plain, unit: 16, columnWidth: 400),
        const ReaderInsets(32, 16),
      );
      final deep = BlockLayout(marginStartSteps: 12, marginEndSteps: 12);
      final capped = resolveInsets(deep, unit: 16, columnWidth: 300);
      expect(capped.start + capped.end, closeTo(300 * 0.4, 0.001));
      expect(capped.start, capped.end);
      expect(
        resolveInsets(BlockLayout.none, unit: 16, columnWidth: 300),
        ReaderInsets.none,
      );
    });

    test(
      'the gap is the larger of the adjoining spacings plus the default',
      () {
        final a = BlockLayout(spacingAfterSteps: 3);
        final b = BlockLayout(spacingBeforeSteps: 1);
        expect(
          gapAbove(layout: b, previous: a, defaultGap: 10, spacingUnit: 8),
          10 + 3 * 8,
        );
        expect(
          gapAbove(layout: a, previous: b, defaultGap: 10, spacingUnit: 8),
          10,
        );
        expect(
          gapAbove(layout: b, previous: null, defaultGap: 10, spacingUnit: 8),
          8,
        );
      },
    );

    test('indent never exceeds a quarter of the column', () {
      final l = BlockLayout(indentSteps: 8);
      expect(resolveIndent(l, unit: 16, columnWidth: 200), 50);
      expect(resolveIndent(l, unit: 16, columnWidth: 1000), 128);
    });

    test('right-to-left languages and neutralised addresses', () {
      expect(isRightToLeftLanguage('ar'), isTrue);
      expect(isRightToLeftLanguage('he-IL'), isTrue);
      expect(isRightToLeftLanguage('en'), isFalse);
      expect(isRightToLeftLanguage(null), isFalse);
      final shown = neutralizeForDisplay('https://a.example/\u202Eevil\u0000');
      expect(shown, contains('[U+202E]'));
      expect(shown, contains('[U+0000]'));
      expect(shown, isNot(contains('\u202E')));
    });
  });

  group('rendering', () {
    testWidgets('every block type is drawn', (tester) async {
      final dir = await imageFolder(tester);
      final rig = ReaderRig(
        FakeReaderSource([everyBlockChapter()], imageDirectory: dir),
        size: const Size(360, 2400),
      );
      await rig.pump(tester);
      await realIo(tester);
      for (final t in [
        'The Lighthouse',
        'A section',
        'quoted line',
        'First bullet',
        'Third item',
        'line one',
        'Aurora',
        'Centred closing line',
      ]) {
        expect(_para(t), findsWidgets, reason: t);
      }
      expect(find.text('\u2022'), findsNWidgets(2));
      expect(find.text('3.'), findsOneWidget);
      expect(find.text('4.'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      // Preformatted and tables scroll sideways inside themselves.
      final sideways = find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      expect(sideways, findsNWidgets(2));
    });

    testWidgets('headings are semantic headers with their level', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ReaderRig(FakeReaderSource([everyBlockChapter()]));
      await rig.pump(tester);
      final h1 = tester.getSemantics(find.text('The Lighthouse'));
      expect(h1.flagsCollection.isHeader, isTrue);
      expect(h1.headingLevel, 1);
      handle.dispose();
    });

    testWidgets('links are links and note markers are tappable links', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ReaderRig(FakeReaderSource([everyBlockChapter()]));
      await rig.pump(tester);
      final link = find.semantics.byLabel(RegExp('web link')).evaluate().first;
      expect(link.flagsCollection.isLink, isTrue);
      final note = find.semantics
          .byPredicate((n) => n.flagsCollection.isLink && n.label == '1')
          .evaluate()
          .first;
      expect(note.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets(
      'an image has its alt text as the label; a broken one shows it',
      (tester) async {
        final handle = tester.ensureSemantics();
        const chapter = TextChapter(
          id: 'c0',
          title: 'Pics',
          blocks: [
            TextImageBlock(
              path: 'img/missing.png',
              altText: 'A lost map',
              width: 100,
              height: 50,
            ),
            TextImageBlock(path: 'img/second.png', width: 100, height: 50),
            TextImageBlock(path: 'https://tracker.example/pixel.gif'),
          ],
        );
        final rig = ReaderRig(FakeReaderSource([chapter]));
        await rig.pump(tester);
        await realIo(tester);
        expect(find.text('A lost map'), findsOneWidget);
        expect(find.bySemanticsLabel('A lost map'), findsOneWidget);
        expect(find.bySemanticsLabel('Illustration 2 of 3'), findsOneWidget);
        handle.dispose();
      },
    );

    testWidgets('an image reserves its aspect ratio before it decodes', (
      tester,
    ) async {
      final dir = await imageFolder(tester);
      final chapter = TextChapter(
        id: 'c0',
        title: 'Pics',
        blocks: [
          paragraph(0, 0),
          const TextImageBlock(
            path: 'img/pic.png',
            altText: 'pic',
            width: 300,
            height: 150,
          ),
          paragraph(0, 1),
        ],
      );
      final rig = ReaderRig(FakeReaderSource([chapter], imageDirectory: dir));
      await rig.pump(tester);
      final before = tester.getSize(find.byType(AspectRatio));
      expect(before.width / before.height, closeTo(2, 0.01));
      final heightBefore = tester.getRect(find.byKey(readerBlockKey(2))).top;
      await realIo(tester);
      expect(tester.getSize(find.byType(AspectRatio)), before);
      expect(tester.getRect(find.byKey(readerBlockKey(2))).top, heightBefore);
    });

    testWidgets('block layout: alignment, margins, indent and gap', (
      tester,
    ) async {
      final chapter = TextChapter(
        id: 'c0',
        title: 'L',
        blocks: [
          paragraph(0, 0),
          ParagraphBlock(
            const [TextRun('AAAA short end line')],
            layout: BlockLayout(
              alignment: BlockAlignment.end,
              marginStartSteps: 2,
              marginEndSteps: 1,
              spacingBeforeSteps: 3,
            ),
          ),
          ParagraphBlock(
            const [TextRun('BBBB short centred line')],
            layout: BlockLayout(
              alignment: BlockAlignment.center,
              spacingBeforeSteps: 1,
            ),
          ),
        ],
      );
      final rig = ReaderRig(FakeReaderSource([chapter]));
      await rig.pump(tester);
      final colLeft = tester.getRect(find.byKey(readerGutterKey(0))).right;
      final a = tester.getRect(_para('AAAA'));
      final col = tester.getRect(find.byKey(readerBlockKey(1)));
      // Margins: 2 steps at the start (32 px at the 100% step) and 1 at the
      // end (16 px), the text itself aligned to the end.
      expect(a.left, greaterThanOrEqualTo(colLeft + 32 - 0.5));
      expect(a.right, closeTo(col.right - 24 - 16, 0.6));
      // The gap above A is the paragraph gap plus 3 spacing steps of 8.
      final p0 = tester.getRect(find.byKey(readerBlockKey(0)));
      final styles = ReaderTextStyles.resolve(
        rig.appearance.value,
        GolpoTheme.dark().extension<GolpoPalette>()!,
      );
      expect(a.top - p0.bottom, closeTo(styles.paragraphSpacing + 3 * 8, 0.6));
      final b = tester.getRect(_para('BBBB'));
      expect(
        (b.center.dx - (360 / 2 + readerGutterWidth / 2)).abs(),
        lessThan(1),
      );
    });
  });

  group('chapters in memory', () {
    testWidgets('at most two chapters are resident through a whole book', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(5, 12)));
      await rig.pump(tester);
      var most = 0;
      for (var i = 0; i < 60; i++) {
        await rig.scrollBy(tester, -1500);
        most = most < rig.controller.residentChapters.length
            ? rig.controller.residentChapters.length
            : most;
        expect(rig.controller.residentChapters.length, lessThanOrEqualTo(2));
      }
      expect(rig.controller.currentChapter, 4);
      expect(rig.source.loads.toSet().length, 5);
      expect(most, 2);
      // Going back up reloads what was dropped.
      for (var i = 0; i < 60; i++) {
        await rig.scrollBy(tester, 1500);
        expect(rig.controller.residentChapters.length, lessThanOrEqualTo(2));
      }
      expect(rig.controller.currentChapter, 0);
      expect(_para('C0P0'), findsOneWidget);
    });

    testWidgets('dropping or loading a chapter never moves the top block', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(4, 12)));
      await rig.pump(tester);
      var changes = 0;
      var before = Set.of(rig.controller.residentChapters);
      for (var i = 0; i < 9; i++) {
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -700),
          warnIfMissed: false,
        );
        await tester.pump();
        final loc = rig.controller.location!;
        final y = rig.topBlockY(tester)!;
        for (var k = 0; k < 4; k++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        final after = rig.controller.location!;
        expect(after.chapterIndex, loc.chapterIndex);
        expect(after.blockIndex, loc.blockIndex);
        expect(rig.topBlockY(tester), closeTo(y, 0.5), reason: 'step $i');
        final now = Set.of(rig.controller.residentChapters);
        if (now.difference(before).isNotEmpty ||
            before.difference(now).isNotEmpty) {
          changes++;
        }
        before = now;
      }
      expect(changes, greaterThanOrEqualTo(2));
      expect(before.length, lessThanOrEqualTo(2));
    });

    testWidgets('a slow chapter above shows a placeholder and loads in place', (
      tester,
    ) async {
      final source = FakeReaderSource(plainChapters(4, 30))..hold(1);
      final rig = ReaderRig(
        source,
        start: const TextLocation(chapterIndex: 2, blockIndex: 15),
      );
      await rig.pump(tester);
      expect(rig.controller.residentChapters, {2});
      // Scroll up until chapter 1 is wanted; its load is held.
      for (var i = 0; i < 12 && !source.loads.contains(1); i++) {
        await rig.scrollBy(tester, 300);
      }
      expect(source.loads, contains(1));
      expect(rig.controller.residentChapters, isNot(contains(1)));
      final top = rig.controller.location!;
      final y = rig.topBlockY(tester)!;
      source.release(1);
      await rig.settle(tester);
      expect(rig.controller.residentChapters, contains(1));
      expect(rig.controller.location!.blockIndex, top.blockIndex);
      expect(rig.topBlockY(tester), closeTo(y, 0.5));
    });

    testWidgets('a chapter that fails to load offers Retry in place', (
      tester,
    ) async {
      final source = FakeReaderSource(plainChapters(3, 12))..failOnce.add(1);
      final rig = ReaderRig(
        source,
        start: const TextLocation(chapterIndex: 0, blockIndex: 8),
      );
      await rig.pump(tester);
      for (
        var i = 0;
        i < 10 && find.byKey(readerChapterRetryKey).evaluate().isEmpty;
        i++
      ) {
        await rig.scrollBy(tester, -400);
      }
      expect(find.byKey(readerChapterRetryKey), findsOneWidget);
      await tester.ensureVisible(find.byKey(readerChapterRetryKey));
      await rig.settle(tester);
      await tester.tap(find.byKey(readerChapterRetryKey));
      await rig.settle(tester);
      expect(find.byKey(readerChapterRetryKey), findsNothing);
      expect(rig.controller.residentChapters, contains(1));
      expect(_para('C1P'), findsWidgets);
    });
  });

  group('links', () {
    testWidgets('a note reference jumps to the note and Back returns', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      expect(find.byKey(readerBackKey), findsNothing);
      await tester.tapOnText(find.textRange.ofSubstring('[7]'));
      await rig.settle(tester);
      expect(rig.controller.location!.chapterIndex, 1);
      expect(rig.controller.location!.blockIndex, 5);
      expect(rig.topBlockY(tester)!, closeTo(0, 20));
      expect(_para('NOTE-SEVEN'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(readerBackKey)).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.byKey(readerBackKey));
      await rig.settle(tester);
      expect(rig.controller.location!.chapterIndex, 0);
      expect(rig.controller.location!.blockIndex, 0);
      expect(find.byKey(readerBackKey), findsNothing);
      expect(rig.controller.canGoBack, isFalse);
    });

    testWidgets('system Back pops the internal stack first', (tester) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('[7]'));
      await rig.settle(tester);
      expect(rig.controller.canGoBack, isTrue);
      await tester.binding.handlePopRoute();
      await rig.settle(tester);
      expect(rig.controller.canGoBack, isFalse);
      expect(rig.controller.location!.chapterIndex, 0);
    });

    testWidgets('a link to a missing anchor goes nowhere', (tester) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('broken one'));
      await rig.settle(tester);
      expect(rig.controller.location!.chapterIndex, 0);
      expect(rig.controller.canGoBack, isFalse);
    });

    testWidgets('the Back stack is bounded', (tester) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      for (var i = 0; i < readerMaxBackStack + 6; i++) {
        await rig.controller.followLink(
          i.isEven
              ? const InternalLinkTarget('c1', 'n1')
              : const InternalLinkTarget('c0'),
        );
        await rig.settle(tester);
      }
      var pops = 0;
      while (rig.controller.canGoBack) {
        await rig.controller.goBack();
        await rig.settle(tester);
        pops++;
      }
      expect(pops, readerMaxBackStack);
    });

    testWidgets('an external link asks first and shows the full address', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      final shown = tester.widget<SelectableText>(
        find.byKey(externalLinkAddressKey),
      );
      expect(shown.data, 'https://example.org/page');
      expect(rig.launcher.opened, isEmpty);
      await tester.tap(find.byKey(externalLinkCancelKey));
      await rig.settle(tester);
      expect(rig.launcher.opened, isEmpty);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      await tester.tap(find.byKey(externalLinkOpenKey));
      await rig.settle(tester);
      expect(rig.launcher.opened, [Uri.parse('https://example.org/page')]);
    });

    Future<ReaderRig> externalRig(WidgetTester tester, String url) async {
      final rig = ReaderRig(
        FakeReaderSource([
          TextChapter(
            id: 'c0',
            title: 'x',
            blocks: [
              ParagraphBlock([
                const TextRun('See '),
                LinkSpan(ExternalLinkTarget(url), [const TextRun('here')]),
              ]),
            ],
          ),
        ]),
      );
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('here'));
      await rig.settle(tester);
      return rig;
    }

    testWidgets('a very long address is shown in full, the host included', (
      tester,
    ) async {
      final url = 'https://host.example/${'segment/' * 40}end?q=${'x' * 200}';
      await externalRig(tester, url);
      expect(
        tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data,
        url,
      );
      expect(find.text('Site: host.example'), findsOneWidget);
    });

    testWidgets('look-alike hosts are flagged', (tester) async {
      await externalRig(tester, 'https://xn--80ak6aa92e.com/login');
      expect(find.textContaining('international characters'), findsOneWidget);
    });

    for (final url in [
      'file:///etc/passwd',
      'javascript:alert(1)',
      'mailto:someone@example.org',
      'tel:+4912345',
      'ftp://example.org/file',
      'golpo://settings',
      'https://user:secret@example.org/',
      'https://example.org/a\u202Eb',
    ]) {
      testWidgets('the address $url is ignored', (tester) async {
        final rig = await externalRig(tester, url);
        expect(find.byKey(externalLinkAddressKey), findsNothing);
        expect(rig.launcher.opened, isEmpty);
      });
    }

    testWidgets('the reader makes no network request', (tester) async {
      final recorder = _RecordingHttp();
      HttpOverrides.global = recorder;
      addTearDown(() => HttpOverrides.global = null);
      final rig = ReaderRig(
        FakeReaderSource([
          TextChapter(
            id: 'c0',
            title: 'x',
            blocks: [
              paragraph(0, 0),
              const TextImageBlock(
                path: 'https://tracker.example/pixel.gif',
                altText: 'tracker',
              ),
              const TextImageBlock(path: 'img/../../etc/passwd'),
              const ParagraphBlock([
                LinkSpan(ExternalLinkTarget('https://example.org/'), [
                  TextRun('out'),
                ]),
              ]),
            ],
          ),
        ]),
      );
      await rig.pump(tester);
      await realIo(tester);
      await tester.tapOnText(find.textRange.ofSubstring('out'));
      await rig.settle(tester);
      expect(recorder.requests, 0);
      expect(find.text('tracker'), findsOneWidget);
    });
  });

  group('position', () {
    testWidgets('restores to a line of the saved paragraph', (tester) async {
      final rig = ReaderRig(
        FakeReaderSource(plainChapters(4, 12)),
        start: const TextLocation(
          chapterIndex: 2,
          blockIndex: 7,
          charOffset: 150,
        ),
      );
      await rig.pump(tester);
      final loc = rig.controller.location!;
      expect(loc.chapterIndex, 2);
      expect(loc.blockIndex, 7);
      expect(loc.charOffset, inInclusiveRange(150 - 60, 150));
    });

    testWidgets('a saved place past the end is clamped', (tester) async {
      final rig = ReaderRig(
        FakeReaderSource(plainChapters(3, 5)),
        start: const TextLocation(chapterIndex: 99, blockIndex: 99),
      );
      await rig.pump(tester);
      expect(rig.controller.location!.chapterIndex, 2);
      expect(rig.controller.location!.blockIndex, 4);
    });

    testWidgets('the position is reported once the scroll has rested', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(3, 12)));
      await rig.pump(tester);
      await tester.pump(const Duration(seconds: 1));
      rig.reported.clear();
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -900),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.reported, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(rig.reported, hasLength(1));
      expect(rig.reported.single, rig.controller.location);
      expect(rig.reported.single.blockIndex, greaterThan(0));
    });

    testWidgets('a font size change keeps the top paragraph', (tester) async {
      final rig = ReaderRig(
        FakeReaderSource(plainChapters(3, 12)),
        start: const TextLocation(
          chapterIndex: 1,
          blockIndex: 6,
          charOffset: 100,
        ),
      );
      await rig.pump(tester);
      final before = rig.controller.location!;
      final sizeBefore = tester.getSize(_para('C1P6').first);
      for (final step in [4, 6, 9, 0]) {
        rig.appearance.value = rig.appearance.value.copyWith(fontStep: step);
        await rig.settle(tester);
        final after = rig.controller.location!;
        expect(after.chapterIndex, before.chapterIndex, reason: 'step $step');
        expect(after.blockIndex, before.blockIndex, reason: 'step $step');
        final row = rig.rowRect(tester, rig.source.globalIndex(1, 6))!;
        expect(row.top, lessThanOrEqualTo(1));
        expect(row.bottom, greaterThan(0));
      }
      expect(tester.getSize(_para('C1P6').first), isNot(sizeBefore));
    });

    testWidgets('a margin or spacing change keeps the top paragraph', (
      tester,
    ) async {
      final rig = ReaderRig(
        FakeReaderSource(plainChapters(3, 12)),
        start: const TextLocation(chapterIndex: 1, blockIndex: 4),
      );
      await rig.pump(tester);
      rig.appearance.value = rig.appearance.value.copyWith(
        margin: ReaderMargin.wide,
        lineSpacing: ReaderLineSpacing.relaxed,
      );
      await rig.settle(tester);
      expect(rig.controller.location!.blockIndex, 4);
      expect(rig.controller.location!.chapterIndex, 1);
    });
  });

  group('landing deep in a tall paragraph (TXT-230)', () {
    // One paragraph of 500 words (3000 characters, a word is "w0000 " = 6
    // characters, so word n starts at character 6 n) that spans many
    // viewports, between short paragraphs and chapters.
    const tallChapter = 1;
    const tallBlock = 3;
    final tallText = [
      for (var i = 0; i < 500; i++) 'w${i.toString().padLeft(4, '0')}',
    ].join(' ');
    List<TextChapter> chapters() => [
      plainChapter(0, 6),
      TextChapter(
        id: 'c1',
        title: 'Tall',
        blocks: [
          for (var b = 0; b < tallBlock; b++) paragraph(1, b),
          ParagraphBlock([TextRun(tallText)], layout: BlockLayout.none),
          for (var b = tallBlock + 1; b < tallBlock + 6; b++) paragraph(1, b),
        ],
      ),
      plainChapter(2, 6),
    ];
    const narrow = Size(320, 228);
    const wide = Size(480, 228);

    /// How far below the top of the view the line holding [char] of the tall
    /// paragraph starts, and the height of that line.
    (double, double) lineOf(
      WidgetTester tester,
      ReaderRig rig,
      int char, [
      int block = tallBlock,
    ]) {
      final g = rig.source.globalIndex(tallChapter, block);
      final paragraph = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byKey(readerBlockKey(g)),
              matching: find.byType(RichText),
            )
            .first,
      );
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: char, extentOffset: char + 1),
          )
          .first;
      final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      final top = paragraph.localToGlobal(Offset(0, box.top)).dy - viewTop;
      return (top, box.bottom - box.top);
    }

    void expectOnTopLine(
      WidgetTester tester,
      ReaderRig rig,
      int char,
      String reason,
    ) {
      final (top, height) = lineOf(tester, rig, char);
      expect(top, greaterThan(-1), reason: '$reason: anchor not above the top');
      expect(top, lessThan(height), reason: '$reason: anchor on the top line');
      final here = rig.controller.location!;
      expect(here.chapterIndex, tallChapter, reason: reason);
      expect(here.blockIndex, tallBlock, reason: reason);
      expect(here.charOffset, lessThanOrEqualTo(char), reason: reason);
      expect(char - here.charOffset, lessThan(60), reason: reason);
    }

    Future<ReaderRig> open(
      WidgetTester tester,
      int char, [
      Size size = narrow,
    ]) async {
      final rig = ReaderRig(
        FakeReaderSource(chapters()),
        size: size,
        start: TextLocation(
          chapterIndex: tallChapter,
          blockIndex: tallBlock,
          charOffset: char,
        ),
      );
      await rig.pump(tester);
      return rig;
    }

    void resize(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
    }

    for (final drag in [300.0, 900.0, 1700.0, 2600.0]) {
      testWidgets('scrolled by $drag, then widths and sizes', (tester) async {
        final rig = await open(tester, 0);
        await rig.scrollBy(tester, -drag);
        final original = rig.controller.location!;
        final char = original.charOffset;
        expect(original.blockIndex, tallBlock);
        expect(char, greaterThan(0));
        final base = rig.appearance.value;

        resize(tester, wide);
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'wider');
        resize(tester, narrow);
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'narrow again');
        for (final step in [3, 6, 0, base.fontStep]) {
          rig.appearance.value = rig.appearance.value.copyWith(fontStep: step);
          await rig.settle(tester);
          expectOnTopLine(tester, rig, char, 'font step $step');
        }
        expect(rig.controller.location, original, reason: 'round trip');
      });
    }

    // Paragraphs a little taller than the view, one after another: flinging
    // through them and then changing the width or the height re-lands in a
    // block that was not the centre of the list before.
    for (final fling in [300.0, 600.0, 900.0, 1500.0]) {
      testWidgets('flung by $fling through taller paragraphs, then turns', (
        tester,
      ) async {
        final rig = ReaderRig(
          FakeReaderSource(layoutChapters()),
          size: const Size(320, 180),
          start: const TextLocation(chapterIndex: 1, blockIndex: 12),
        );
        await rig.pump(tester);
        await tester.fling(
          find.byType(CustomScrollView),
          Offset(0, -fling),
          1500,
        );
        await rig.settle(tester);
        final original = rig.controller.location!;
        final g = original.blockIndex;
        for (final size in const [
          Size(280, 228),
          Size(320, 180),
          Size(480, 160),
          Size(320, 180),
        ]) {
          resize(tester, size);
          await rig.settle(tester);
          final p = tester.renderObject<RenderParagraph>(
            find
                .descendant(
                  of: find.byKey(readerBlockKey(rig.source.globalIndex(1, g))),
                  matching: find.byType(RichText),
                )
                .first,
          );
          final box = p
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: original.charOffset,
                  extentOffset: original.charOffset + 1,
                ),
              )
              .first;
          final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
          final top = p.localToGlobal(Offset(0, box.top)).dy - viewTop;
          expect(top, greaterThan(-1), reason: '$size: not above the top');
          expect(
            top,
            lessThan(box.bottom - box.top),
            reason: '$size: top line',
          );
        }
        expect(rig.controller.location, original, reason: 'round trip');
      });
    }

    // A position saved at one width (the line start it reported) is restored
    // at another, as after an app restart on a different window.
    for (final char in [600, 1500, 2994]) {
      testWidgets(
        'a saved place $char restores on the same line at any width',
        (tester) async {
          final saved = (await open(tester, char)).controller.location!;
          for (final size in [wide, const Size(240, 228)]) {
            final rig = await open(tester, saved.charOffset, size);
            expectOnTopLine(tester, rig, saved.charOffset, 'restored at $size');
          }
        },
      );
    }

    for (final char in [60, 600, 1500, 2700, 2994]) {
      testWidgets('anchor $char: restore, widths, sizes, spacing', (
        tester,
      ) async {
        final rig = await open(tester, char);
        expectOnTopLine(tester, rig, char, 'on open');
        final original = rig.controller.location!;
        final base = rig.appearance.value;

        resize(tester, wide);
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'wider');
        resize(tester, narrow);
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'narrow again');
        expect(rig.controller.location, original, reason: 'round trip');

        for (final step in [3, 6, 0, base.fontStep]) {
          rig.appearance.value = rig.appearance.value.copyWith(fontStep: step);
          await rig.settle(tester);
          expectOnTopLine(tester, rig, char, 'font step $step');
        }
        expect(rig.controller.location, original, reason: 'font round trip');

        rig.appearance.value = rig.appearance.value.copyWith(
          margin: ReaderMargin.wide,
          lineSpacing: ReaderLineSpacing.relaxed,
        );
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'margin and spacing');
        rig.appearance.value = base;
        await rig.settle(tester);
        expectOnTopLine(tester, rig, char, 'margin and spacing back');
        expect(rig.controller.location, original, reason: 'look round trip');
      });
    }
  });

  group('margin marker gutter and paragraph actions', () {
    testWidgets('the gutter stays free at the largest size and widest margin', (
      tester,
    ) async {
      final rig = ReaderRig(
        FakeReaderSource([everyBlockChapter()]),
        appearance: const ReaderAppearance(
          fontStep: ReaderAppearance.maxFontStep,
          typeface: ReaderTypeface.sans,
          margin: ReaderMargin.wide,
        ),
        size: const Size(320, 640),
      );
      await rig.pump(tester);
      final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
      expect(gutter.width, readerGutterWidth);
      expect(gutter.left, greaterThanOrEqualTo(0));
      expect(gutter.right, lessThanOrEqualTo(320));
      for (final r in rig.textRects(tester)) {
        expect(r.overlaps(gutter), isFalse, reason: '$r overlaps $gutter');
      }
    });

    testWidgets('tapping a paragraph offers both actions and dismisses', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(2, 12)));
      await rig.pump(tester);
      await tester.tap(_para('C0P1'));
      await rig.settle(tester);
      for (final key in [readerHearingThisKey, readerListenFromHereKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
      expect(find.text("I'm hearing this"), findsOneWidget);
      expect(find.text('Listen from about here'), findsOneWidget);
      await tester.tapAt(const Offset(180, 20));
      await rig.settle(tester);
      expect(find.byKey(readerHearingThisKey), findsNothing);
      expect(rig.hearing, isEmpty);
      await tester.tap(_para('C0P1'));
      await rig.settle(tester);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await rig.settle(tester);
      expect(rig.listening, hasLength(1));
      expect(rig.listening.single.chapterIndex, 0);
      expect(rig.listening.single.blockIndex, 1);
    });

    testWidgets('a tap on a link does not open the paragraph actions', (
      tester,
    ) async {
      final rig = ReaderRig(
        FakeReaderSource([
          const TextChapter(
            id: 'c0',
            title: 'x',
            blocks: [
              ParagraphBlock([
                TextRun('See '),
                LinkSpan(ExternalLinkTarget('https://example.org/'), [
                  TextRun('here'),
                ]),
              ]),
            ],
          ),
        ]),
      );
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('here'));
      await rig.settle(tester);
      expect(find.byKey(readerHearingThisKey), findsNothing);
      expect(find.byKey(externalLinkAddressKey), findsOneWidget);
    });

    testWidgets('text can be selected', (tester) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(1, 3)));
      await rig.pump(tester);
      expect(find.byType(SelectionArea), findsOneWidget);
    });
  });

  group('accessibility and scaling', () {
    testWidgets('200 percent system text at the largest step fits 320 pt', (
      tester,
    ) async {
      final rig = ReaderRig(
        FakeReaderSource([plainChapter(0, 6), everyBlockChapter(c: 1)]),
        appearance: const ReaderAppearance(
          fontStep: ReaderAppearance.maxFontStep,
          typeface: ReaderTypeface.sans,
          margin: ReaderMargin.wide,
        ),
        size: const Size(320, 640),
        textScale: 2,
      );
      await rig.pump(tester);
      for (var i = 0; i < 6; i++) {
        for (final r in rig.textRects(tester)) {
          expect(r.left, greaterThanOrEqualTo(-0.01));
          expect(r.right, lessThanOrEqualTo(320.01), reason: '$r');
        }
        await rig.scrollBy(tester, -500);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('reading order follows the screen top to bottom', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ReaderRig(FakeReaderSource(plainChapters(1, 4)));
      await rig.pump(tester);
      final labels = <String>[];
      void walk(SemanticsNode n) {
        if (RegExp(r'C0P\d').hasMatch(n.label)) {
          labels.add(RegExp(r'C0P\d').firstMatch(n.label)!.group(0)!);
        }
        for (final c in n.debugListChildrenInOrder(
          DebugSemanticsDumpOrder.traversalOrder,
        )) {
          walk(c);
        }
      }

      walk(tester.getSemantics(find.byType(CustomScrollView)));
      expect(labels.take(3), ['C0P0', 'C0P1', 'C0P2']);
      handle.dispose();
    });

    testWidgets('a right-to-left text mirrors start and end', (tester) async {
      final rig = ReaderRig(
        FakeReaderSource([plainChapter(0, 3)], language: 'ar'),
      );
      await rig.pump(tester);
      final gutter = tester.getRect(find.byKey(readerGutterKey(0)));
      final text = tester.getRect(_para('C0P0'));
      expect(gutter.left, greaterThanOrEqualTo(text.right - 0.5));
      expect(gutter.right, closeTo(360 - 24, 0.5));
    });
  });

  group('large chapters', () {
    testWidgets('a 5000 block chapter builds only what is near the screen', (
      tester,
    ) async {
      final rig = ReaderRig(FakeReaderSource([plainChapter(0, 5000)]));
      await rig.pump(tester);
      var built = find.byType(ReaderBlockView).evaluate().length;
      expect(built, lessThan(30));
      for (var i = 0; i < 30; i++) {
        await rig.scrollBy(tester, -900);
        built = find.byType(ReaderBlockView).evaluate().length;
        expect(built, lessThan(30));
      }
      expect(rig.controller.location!.blockIndex, greaterThan(50));
    });
  });

  group('states', () {
    ReaderHost host(
      ReaderOpen open, {
      VoidCallback? fix,
      VoidCallback? unlink,
    }) => ReaderHost(
      open: open,
      appearance: const ReaderAppearance(typeface: ReaderTypeface.sans),
      launcher: const UnwiredExternalLinkLauncher(),
      missingFileAction: 'Add the file again',
      onFixMissingFile: fix,
      onUnlink: unlink,
    );

    Future<void> pumpHost(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GolpoTheme.dark(),
          home: Scaffold(body: child),
        ),
      );
      await tester.pump();
    }

    testWidgets('progress while the cache rebuilds, then the reader', (
      tester,
    ) async {
      final done = Completer<ReaderOpenOutcome>();
      late void Function(double?) progress;
      await pumpHost(
        tester,
        host((p) {
          progress = p;
          return done.future;
        }),
      );
      progress(0.4);
      await tester.pump();
      expect(find.text('Preparing the text, 40 percent'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(find.byKey(readerProgressKey))
            .value,
        0.4,
      );
      done.complete(ReaderOpened(FakeReaderSource([plainChapter(0, 3)])));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_para('C0P0'), findsOneWidget);
    });

    testWidgets('the file-missing state names the fix', (tester) async {
      var fixed = 0;
      await pumpHost(
        tester,
        host((_) async => const ReaderFileMissing(), fix: () => fixed++),
      );
      await tester.pump();
      expect(find.text('Text file missing'), findsOneWidget);
      await tester.tap(find.byKey(readerFixMissingKey));
      expect(fixed, 1);
      expect(find.text('Add the file again'), findsOneWidget);
    });

    testWidgets('a failing open shows Retry and Unlink and never throws', (
      tester,
    ) async {
      var opens = 0;
      var unlinked = 0;
      await pumpHost(
        tester,
        host((_) async {
          opens++;
          throw StateError('converter blew up');
        }, unlink: () => unlinked++),
      );
      await tester.pump();
      expect(find.text('This text could not be opened'), findsOneWidget);
      await tester.tap(find.byKey(readerRetryOpenKey));
      await tester.pump();
      await tester.pump();
      expect(opens, 2);
      await tester.tap(find.byKey(readerUnlinkKey));
      expect(unlinked, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('goldens', () {
    for (final dark in [true, false]) {
      testWidgets('a chapter with every block, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final dir = await imageFolder(tester);
        final rig = ReaderRig(
          FakeReaderSource([everyBlockChapter()], imageDirectory: dir),
          size: const Size(360, 1300),
          dark: dark,
        );
        await rig.pump(tester);
        await realIo(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/reader_every_block_${dark ? 'dark' : 'light'}.png',
          ),
        );
      }, tags: ['golden']);
    }
  });
}

final class _RecordingHttp extends HttpOverrides {
  int requests = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    requests++;
    throw StateError('the reader must not use the network');
  }
}
