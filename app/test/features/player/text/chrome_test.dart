// The reader chrome and the composed reader (task 2.14): the chapter title,
// the contents sheet with the current chapter highlighted, the single-entry
// fallback, the appearance sheet, the states, saving and restoring the
// position, announcements, 200% text, goldens, and one case on the real
// companion composition.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_text.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_host.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chrome_harness.dart';
import '../../../support/companion_text_wiring_rig.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

String _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(readerChapterTitleKey)).data!;

void main() {
  setUpAll(ensureGolpoFonts);

  group('plain titles', () {
    test('control, hidden and direction characters go, white space folds', () {
      expect(
        readerPlainTitle('  A\u0000 \n\tB\u202E\u200Bc\u00A0 d  '),
        'A Bc d',
      );
      expect(readerPlainTitle('<b>Book One</b>'), '<b>Book One</b>');
      expect(readerPlainTitle('\u200B\n'), '');
    });

    test('long titles are cut', () {
      final cut = readerPlainTitle('x' * 500);
      expect(cut.runes.length, readerTitleMaxChars + 1);
      expect(cut.endsWith('…'), isTrue);
    });
  });

  group('chapter title', () {
    testWidgets('shows the chapter at the top and follows the scroll', (
      tester,
    ) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(3)));
      await rig.pump(tester);
      expect(_title(tester), 'Title 0');
      await rig.controller!.jumpTo(const TextLocation(chapterIndex: 2));
      await rig.settle(tester);
      expect(_title(tester), 'Title 2');
      // By touch too.
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, 4000),
        warnIfMissed: false,
      );
      await rig.settle(tester);
      expect(_title(tester), isNot('Title 2'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('is a header, truncated and plain text', (tester) async {
      final handle = tester.ensureSemantics();
      final chapters = [
        plainChapter(0, 3, title: '<b>${'Long ' * 80}</b>\u202E'),
        plainChapter(1, 3),
      ];
      final rig = ChromeRig(FakeReaderSource(chapters));
      await rig.pump(tester);
      final text = tester.widget<Text>(find.byKey(readerChapterTitleKey));
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.data, startsWith('<b>Long Long'));
      expect(text.data, isNot(contains('\u202E')));
      expect(
        tester
            .getSemantics(find.byKey(readerChapterTitleKey))
            .flagsCollection
            .isHeader,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('announces a new chapter once, politely and after it settles', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ChromeRig(FakeReaderSource(titledChapters(4)));
      await rig.pump(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(rig.said, isEmpty, reason: 'opening is not a move');
      await rig.controller!.jumpTo(const TextLocation(chapterIndex: 1));
      await rig.settle(tester);
      await rig.controller!.jumpTo(const TextLocation(chapterIndex: 3));
      await rig.settle(tester);
      expect(rig.said, isEmpty, reason: 'not while the scroll is moving');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.said, ['Chapter 4, Title 3']);
      await tester.pump(const Duration(seconds: 2));
      expect(rig.said, hasLength(1), reason: 'once per change');
      handle.dispose();
    });
  });

  group('contents', () {
    testWidgets('lists the chapters, marks the current one in words and '
        'jumps to the one chosen', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = ChromeRig(FakeReaderSource(titledChapters(3)));
      await rig.pump(tester);
      await rig.openContents(tester);
      expect(find.byKey(readerContentsListKey), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(readerContentsRowKey(0))).label,
        'Chapter 1 of 3, Title 0, current chapter',
      );
      expect(
        tester.getSemantics(find.byKey(readerContentsRowKey(1))).label,
        'Chapter 2 of 3, Title 1',
      );
      expect(
        tester.getSemantics(find.byKey(readerContentsRowKey(2))).label,
        'Chapter 3 of 3, Title 2',
      );
      await tester.tap(find.byKey(readerContentsRowKey(2)));
      await rig.settle(tester);
      expect(find.byKey(readerContentsListKey), findsNothing);
      expect(rig.controller!.location!.chapterIndex, 2);
      expect(_title(tester), 'Title 2');
      expect(rig.controller!.canGoBack, isFalse);
      // Reopened, the highlight moved with the text.
      await rig.openContents(tester);
      expect(
        tester.getSemantics(find.byKey(readerContentsRowKey(2))).label,
        'Chapter 3 of 3, Title 2, current chapter',
      );
      await tester.pump(const Duration(seconds: 2));
      handle.dispose();
    });

    testWidgets('a text with one chapter lists "Whole text"', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = ChromeRig(
        FakeReaderSource([plainChapter(0, 6, title: 'Book')]),
      );
      await rig.pump(tester);
      await rig.openContents(tester);
      expect(find.text('Whole text'), findsOneWidget);
      expect(find.byKey(readerContentsRowKey(1)), findsNothing);
      expect(
        tester.getSemantics(find.byKey(readerContentsRowKey(0))).label,
        'Whole text, current chapter',
      );
      await tester.tap(find.byKey(readerContentsRowKey(0)));
      await rig.settle(tester);
      expect(find.byKey(readerContentsListKey), findsNothing);
      handle.dispose();
    });

    testWidgets('a long table is built lazily and opens on the current '
        'entry', (tester) async {
      final chapters = [
        for (var c = 0; c < 3000; c++)
          TextChapter(id: 'c$c', title: 'Entry $c', blocks: [paragraph(c, 0)]),
      ];
      final rig = ChromeRig(FakeReaderSource(chapters));
      rig.positions.restoredAt = const TextLocation(chapterIndex: 1500);
      await rig.pump(tester);
      await rig.openContents(tester);
      expect(find.byKey(readerContentsRowKey(1500)), findsOneWidget);
      expect(find.byKey(readerContentsRowKey(0)), findsNothing);
      expect(
        find
            .byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith(
                    'reader-contents-row-',
                  ),
            )
            .evaluate()
            .length,
        lessThan(40),
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('entries inside a chapter jump to their place and nested '
        'entries are indented', (tester) async {
      final picked = <TextLocation>[];
      await ensureGolpoFonts();
      await tester.pumpWidget(
        MaterialApp(
          theme: GolpoTheme.dark(),
          home: Scaffold(
            body: ReaderContentsSheet(
              entries: const [
                ReaderContentsEntry(
                  title: 'Part',
                  target: TextLocation(chapterIndex: 0),
                ),
                ReaderContentsEntry(
                  title: 'Section',
                  target: TextLocation(chapterIndex: 0, blockIndex: 5),
                  depth: 1,
                ),
                ReaderContentsEntry(
                  title: 'Deep',
                  target: TextLocation(chapterIndex: 1),
                  depth: 9,
                ),
              ],
              current: 1,
              chapterCount: 2,
              onPick: picked.add,
            ),
          ),
        ),
      );
      final part = tester.getTopLeft(find.text('Part')).dx;
      final section = tester.getTopLeft(find.text('Section')).dx;
      final deep = tester.getTopLeft(find.text('Deep')).dx;
      expect(section - part, 16);
      expect(deep - part, 16.0 * readerContentsMaxDepth);
      await tester.tap(find.text('Section'));
      expect(picked.single, const TextLocation(chapterIndex: 0, blockIndex: 5));
    });

    test('the current entry is the last one at or before the place', () {
      const entries = [
        ReaderContentsEntry(title: 'a', target: TextLocation(chapterIndex: 0)),
        ReaderContentsEntry(
          title: 'b',
          target: TextLocation(chapterIndex: 0, blockIndex: 4),
        ),
        ReaderContentsEntry(title: 'c', target: TextLocation(chapterIndex: 1)),
      ];
      expect(readerCurrentEntry(entries, null), 0);
      expect(
        readerCurrentEntry(entries, const TextLocation(chapterIndex: 0)),
        0,
      );
      expect(
        readerCurrentEntry(
          entries,
          const TextLocation(chapterIndex: 0, blockIndex: 9),
        ),
        1,
      );
      expect(
        readerCurrentEntry(entries, const TextLocation(chapterIndex: 5)),
        2,
      );
    });

    testWidgets('entry titles are plain text', (tester) async {
      final chapters = [
        plainChapter(0, 3, title: '<i>One</i>\u202E'),
        plainChapter(1, 3, title: '\n\n'),
      ];
      final rig = ChromeRig(FakeReaderSource(chapters));
      await rig.pump(tester);
      await rig.openContents(tester);
      final list = find.byKey(readerContentsListKey);
      expect(
        find.descendant(of: list, matching: find.text('<i>One</i>')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: list, matching: find.text('Chapter 2')),
        findsOneWidget,
      );
    });
  });

  group('external links', () {
    testWidgets('a confirmed link reaches the app launcher', (tester) async {
      final rig = ChromeRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await tester.tapOnText(find.textRange.ofSubstring('web link'));
      await rig.settle(tester);
      expect(rig.launcher.opened, isEmpty, reason: 'not before confirming');
      await tester.tap(find.byKey(externalLinkOpenKey));
      await rig.settle(tester);
      expect(rig.launcher.opened, [Uri.parse('https://example.org/page')]);
    });
  });

  group('appearance', () {
    testWidgets('the button opens the appearance sheet', (tester) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(2)));
      await rig.pump(tester);
      await tester.tap(find.byKey(readerAppearanceButtonKey));
      await rig.settle(tester);
      expect(find.text('Reader appearance'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('no linked text says so', (tester) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(1)), link: null);
      await rig.pump(tester);
      expect(find.byKey(readerNoTextKey), findsOneWidget);
      expect(find.text(readerNoTextTitle), findsOneWidget);
      expect(find.byKey(readerContentsButtonKey), findsNothing);
    });

    testWidgets('a rebuild shows its progress, then the text', (tester) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(2)));
      final done = Completer<ReaderOpenOutcome>();
      rig.openWith = (void Function(double?) progress) {
        progress(0.4);
        return done.future;
      };
      await rig.pump(tester);
      expect(find.byKey(readerProgressKey), findsOneWidget);
      expect(find.text('Preparing the text, 40 percent'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(find.byKey(readerContentsButtonKey))
            .onPressed,
        isNull,
        reason: 'no contents before the text is open',
      );
      done.complete(ReaderOpened(rig.source));
      await rig.settle(tester);
      expect(find.byKey(readerProgressKey), findsNothing);
      expect(find.byType(ReaderView), findsOneWidget);
    });

    testWidgets('a missing file offers the card\'s fix and opens again', (
      tester,
    ) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(2)));
      var missing = true;
      rig.openWith = (void Function(double?) progress) async =>
          missing ? const ReaderFileMissing() : ReaderOpened(rig.source);
      rig.card.state = const CardFileMissing(
        LinkedTextView(
          title: 'The Book',
          formatLabel: 'EPUB',
          sourceLabel: 'x',
          sizeLabel: '1 KB',
        ),
        'Download again',
      );
      await rig.pump(tester);
      expect(find.text('Text file missing'), findsOneWidget);
      expect(find.text('Download again'), findsOneWidget);
      missing = false;
      await tester.tap(find.byKey(readerFixMissingKey));
      await rig.settle(tester);
      expect(rig.card.fixes, 1);
      expect(rig.opens, 2);
      expect(find.byType(ReaderView), findsOneWidget);
    });

    testWidgets('a failed open offers Retry', (tester) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(2)));
      var fail = true;
      rig.openWith = (void Function(double?) progress) async =>
          fail ? throw StateError('boom') : ReaderOpened(rig.source);
      await rig.pump(tester);
      expect(find.text('This text could not be opened'), findsOneWidget);
      fail = false;
      await tester.tap(find.byKey(readerRetryOpenKey));
      await rig.settle(tester);
      expect(find.byType(ReaderView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('position', () {
    testWidgets('opens at the restored place and saves what the reader '
        'reports, flushing on background and on leaving', (tester) async {
      final rig = ChromeRig(FakeReaderSource(titledChapters(3)));
      rig.positions.restoredAt = const TextLocation(
        chapterIndex: 1,
        blockIndex: 2,
      );
      await rig.pump(tester);
      expect(rig.controller!.location!.chapterIndex, 1);
      expect(_title(tester), 'Title 1');
      final session = rig.positions.sessions.single;
      await rig.controller!.jumpTo(const TextLocation(chapterIndex: 2));
      await rig.settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(session.updates, isNotEmpty);
      expect(session.updates.last.chapterIndex, 2);
      // And by touch.
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -250),
        warnIfMissed: false,
      );
      await rig.settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(session.updates.last, rig.controller!.location);
      expect(session.updates.last.blockIndex, greaterThan(0));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(session.flushes, [ReadingSaveTrigger.background]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(session.closed, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(session.closed, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('layout', () {
    testWidgets('200 percent text at 320 points does not clip', (tester) async {
      final handle = tester.ensureSemantics();
      final rig = ChromeRig(
        FakeReaderSource([
          plainChapter(0, 6, title: 'A rather long chapter title ' * 4),
          plainChapter(1, 6, title: 'Two'),
        ]),
        size: const Size(320, 640),
        textScale: 2,
      );
      await rig.pump(tester);
      expect(tester.takeException(), isNull);
      for (final key in [readerContentsButtonKey, readerAppearanceButtonKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
      // The buttons have a line of their own; the rest of the title comes on
      // a tap.
      final title = find.byKey(readerChapterTitleKey);
      expect(
        tester.getRect(title).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byKey(readerContentsButtonKey)).bottom,
        ),
      );
      await tester.tap(title);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(passingMessageKey),
          matching: find.text(tester.widget<Text>(title).data!),
        ),
        findsOneWidget,
      );
      await rig.openContents(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(readerContentsRowKey(0)), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the Back control and the chrome do not overlap', (
      tester,
    ) async {
      final rig = ChromeRig(FakeReaderSource(linkBook()));
      await rig.pump(tester);
      await rig.controller!.followLink(const InternalLinkTarget('c1', 'n1'));
      await rig.settle(tester);
      final back = tester.getRect(find.byKey(readerBackKey));
      for (final key in [
        readerChapterTitleKey,
        readerContentsButtonKey,
        readerAppearanceButtonKey,
      ]) {
        expect(back.overlaps(tester.getRect(find.byKey(key))), isFalse);
      }
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('goldens', () {
    for (final dark in [true, false]) {
      final name = dark ? 'dark' : 'light';
      testWidgets('the chrome over the text, $name', (tester) async {
        final rig = ChromeRig(FakeReaderSource(titledChapters(3)), dark: dark);
        await rig.pump(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/chrome_$name.png'),
        );
      }, tags: ['golden']);

      testWidgets('the contents sheet, $name', (tester) async {
        final rig = ChromeRig(FakeReaderSource(titledChapters(8)), dark: dark);
        rig.positions.restoredAt = const TextLocation(chapterIndex: 2);
        await rig.pump(tester);
        await rig.openContents(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/chrome_contents_$name.png'),
        );
      }, tags: ['golden']);
    }
  });

  group('on the real companion composition', () {
    testWidgets('a linked EPUB opens, scrolls, and reopens where it was '
        'left', (tester) async {
      final rig = await tester.runAsync(CompanionWiringRig.start);
      addTearDown(() => tester.runAsync(rig!.close));
      await tester.runAsync(rig!.launch);
      final bookId = (await tester.runAsync(() => rig.addBook('Wiring')))!;
      await tester.runAsync(() => addThroughCard(rig, bookId));
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 100 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue);
      }

      Future<void> show() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: rig.container,
            child: MaterialApp(
              theme: GolpoTheme.dark(),
              home: Scaffold(body: ReaderScreenBody(bookId: bookId)),
            ),
          ),
        );
      }

      await show();
      await until(() => find.byType(ReaderView).evaluate().isNotEmpty);
      await until(() => find.text('Chapter One').evaluate().isNotEmpty);
      final controller = tester
          .widget<ReaderView>(find.byType(ReaderView))
          .controller!;
      await until(() => controller.location != null);
      unawaited(controller.jumpTo(const TextLocation(chapterIndex: 1)));
      await until(() => find.text('Chapter Two').evaluate().isNotEmpty);
      // Scroll on inside the chapter, and let the reader report it.
      unawaited(
        controller.jumpTo(const TextLocation(chapterIndex: 1, blockIndex: 3)),
      );
      await until(() => controller.location?.blockIndex == 3);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final left = controller.location!;
      TextLocation? saved;
      // Leave: the position is flushed as the widget goes away.
      await tester.pumpWidget(const SizedBox());
      final link = (await tester.runAsync(
        () => rig.composition.service.linkOf(bookId),
      ))!;
      final database = await tester.runAsync(() => rig.database);
      final store = ReadingPositionStore(database: database!);
      // The flush runs as the widget goes away; wait until it is written.
      await until(() {
        unawaited(store.read(bookId, link.id).then((p) => saved = p));
        return saved == left;
      });
      await show();
      await until(() => find.byType(ReaderView).evaluate().isNotEmpty);
      await until(() => find.text('Chapter Two').evaluate().isNotEmpty);
      final again = tester
          .widget<ReaderView>(find.byType(ReaderView))
          .controller!;
      await until(() => again.location != null);
      expect(again.location!.chapterIndex, left.chapterIndex);
      expect(again.location!.blockIndex, left.blockIndex);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
