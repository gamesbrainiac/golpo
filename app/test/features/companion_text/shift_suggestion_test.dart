// The correction the chapter lengths suggest (task 3.31 of
// add-companion-texts), on the Companion text card and on the Review chapter
// matches screen: apply, Undo, leave it, failures, goldens at 200% text on
// 320 pt, and the real composition with a restart. Regenerate the goldens from
// `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/shift_suggestion_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/companion_text_wiring_rig.dart';
import '../../support/fake_shift_port.dart';
import '../../support/match_review_harness.dart';
import '../../theme/font_loader.dart';

const _line = 'From audio chapter 6 on, the text seems to be one chapter off.';

Finder get _suggestion => find.byKey(shiftSuggestionKey);
Finder get _undoBar => find.byKey(chapterMatchesUndoBarKey);

List<int?> _texts(FakeShiftPort shift) => [
  for (final r in shift.review.rows) r.text,
];

final _moved = [for (var i = 0; i < 12; i++) i];

/// Words of the chapters of [_shiftedEpub], in reading order: "Chapter 1" to
/// "Chapter 11" with an "Interlude" after the fifth.
const _paragraphs = [30, 55, 22, 80, 41, 18, 66, 25, 90, 34, 60, 28];

/// An EPUB whose sixth chapter is an unnumbered interlude.
Uint8List _shiftedEpub() {
  final titles = [for (var i = 1; i <= 11; i++) 'Chapter $i']
    ..insert(5, 'Interlude');
  String page(String title, String body) =>
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<html xmlns="http://www.w3.org/1999/xhtml" '
      'xmlns:epub="http://www.idpf.org/2007/ops">'
      '<head><title>$title</title></head><body>$body</body></html>';
  return storedZip([
    ('mimetype', ascii.encode('application/epub+zip')),
    (
      'META-INF/container.xml',
      utf8.encode(
        '<?xml version="1.0"?><container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="c.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>',
      ),
    ),
    (
      'c.opf',
      utf8.encode(
        '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" '
        'version="3.0" unique-identifier="id"><metadata '
        'xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:identifier id="id">golpo-shift-test</dc:identifier>'
        '<dc:title>$wiringEpubTitle</dc:title><dc:language>en</dc:language>'
        '</metadata><manifest><item id="nav" href="nav.xhtml" '
        'media-type="application/xhtml+xml" properties="nav"/>'
        '${[for (var i = 0; i < 12; i++) '<item id="c$i" href="c$i.xhtml" media-type="application/xhtml+xml"/>'].join()}'
        '</manifest><spine>'
        '${[for (var i = 0; i < 12; i++) '<itemref idref="c$i"/>'].join()}'
        '</spine></package>',
      ),
    ),
    (
      'nav.xhtml',
      utf8.encode(
        page(
          'Contents',
          '<nav epub:type="toc"><ol>'
              '${[for (final (i, t) in titles.indexed) '<li><a href="c$i.xhtml">$t</a></li>'].join()}'
              '</ol></nav>',
        ),
      ),
    ),
    for (final (i, t) in titles.indexed)
      (
        'c$i.xhtml',
        utf8.encode(
          page(
            t,
            '<h1>$t</h1>'
            '${'<p>One paragraph of exactly ten words for the length check.</p>' * (_paragraphs[i] * 2)}',
          ),
        ),
      ),
  ]);
}

void main() {
  setUpAll(loadGolpoFonts);

  group('on the review screen', () {
    testWidgets('applying is an ordinary correction with its bar and Undo', (
      tester,
    ) async {
      final shift = shiftedBook();
      final before = shift.review.rows;
      final rig = await pumpReview(tester, shift.review, shift: shift);
      expect(find.text(_line), findsOneWidget);
      expect(rig.said, isEmpty);

      await tester.tap(find.byKey(shiftApplyKey));
      await tester.pumpAndSettle();
      expect(shift.review.calls, contains('set:5:5'));
      expect(_texts(shift), _moved);
      expect(_suggestion, findsNothing);
      expect(
        find.text('Audio chapter 6 changed. 6 later chapters moved too.'),
        findsOneWidget,
      );
      expect(rig.said, [
        'Audio chapter 6 matched to Chapter 5.5. 6 later chapters moved too. '
            '12 of 12 audio chapters matched. '
            'To take it back, use Undo at the bottom of the screen',
      ]);

      await tester.tap(find.byKey(chapterMatchesUndoKey));
      await tester.pumpAndSettle();
      expect(shift.review.rows, before);
      expect(_undoBar, findsNothing);
      expect(find.text(_line), findsOneWidget, reason: 'still not answered');
    });

    testWidgets('leaving it: gone here and on the card, focus on the summary', (
      tester,
    ) async {
      final shift = shiftedBook();
      final before = shift.review.rows;
      final rig = await pumpReview(tester, shift.review, shift: shift);
      await tester.tap(find.byKey(shiftDismissKey));
      await tester.pumpAndSettle();
      expect(shift.dismissed, isTrue);
      expect(shift.review.rows, before);
      expect(_suggestion, findsNothing);
      expect(rig.said, [ShiftText.dismissed]);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'chapter-matches-summary',
      );
      rig.router.pop();
      await tester.pumpAndSettle();
      expect(_suggestion, findsNothing);
    });

    testWidgets('a failure or newer matches move nothing and say so', (
      tester,
    ) async {
      final shift = shiftedBook()..error = StateError('disk');
      final before = shift.review.rows;
      final rig = await pumpReview(tester, shift.review, shift: shift);
      await tester.tap(find.byKey(shiftApplyKey));
      await tester.pumpAndSettle();
      expect(rig.said.last, ChapterReviewText.saveFailed);
      shift.error = StateError('disk');
      await tester.tap(find.byKey(shiftDismissKey));
      await tester.pumpAndSettle();
      expect(rig.said.last, ShiftText.dismissFailed);
      shift.error = const MatchEditException(
        MatchEditProblem.suggestionExpired,
      );
      await tester.tap(find.byKey(shiftApplyKey));
      await tester.pumpAndSettle();
      expect(rig.said.last, ShiftText.expired);
      expect(shift.review.rows, before);
      expect(find.text(_line), findsOneWidget);
    });
  });

  group('on the card', () {
    testWidgets('applying says what moved, with Undo on the card', (
      tester,
    ) async {
      final shift = shiftedBook();
      final before = shift.review.rows;
      final rig = await pumpReview(
        tester,
        shift.review,
        shift: shift,
        openScreen: false,
      );
      expect(find.text('11 of 12 audio chapters matched'), findsOneWidget);
      expect(find.text(_line), findsOneWidget);
      await tester.tap(find.byKey(shiftApplyKey));
      await tester.pumpAndSettle();
      expect(_texts(shift), _moved);
      expect(find.text('12 of 12 audio chapters matched'), findsOneWidget);
      expect(_suggestion, findsNothing);
      expect(rig.said, [
        'Audio chapter 6 changed. 6 later chapters moved too. '
            '12 of 12 audio chapters matched. '
            'To take it back, use Undo on this card',
      ]);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'companion-review',
      );
      await tester.pump(const Duration(hours: 1));
      await tester.tap(find.byKey(chapterMatchesUndoKey));
      await tester.pumpAndSettle();
      expect(shift.review.rows, before);
      expect(rig.said.last, 'Change undone. 11 of 12 audio chapters matched');
      expect(find.text(_line), findsOneWidget);
    });

    testWidgets('Undo goes when the matches are changed on the review screen', (
      tester,
    ) async {
      final shift = shiftedBook();
      final rig = await pumpReview(
        tester,
        shift.review,
        shift: shift,
        openScreen: false,
      );
      await tester.tap(find.byKey(shiftApplyKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(companionReviewKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
      await tester.pumpAndSettle();
      rig.router.pop();
      await tester.pumpAndSettle();
      expect(_undoBar, findsNothing);
      expect(find.text(_line), findsOneWidget);
    });

    testWidgets('leaving it moves nothing; without a suggestion no line', (
      tester,
    ) async {
      final shift = shiftedBook();
      final before = shift.review.rows;
      final rig = await pumpReview(
        tester,
        shift.review,
        shift: shift,
        openScreen: false,
      );
      await tester.tap(find.byKey(shiftDismissKey));
      await tester.pumpAndSettle();
      expect(_suggestion, findsNothing);
      expect(shift.review.rows, before);
      expect(rig.said, [ShiftText.dismissed]);
    });
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('goldens at 200% text on 320 pt, $theme', () {
      Future<void> check(WidgetTester tester, String name) async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${name}_$theme.png'),
        );
      }

      for (final (name, open) in [
        ('shift_card', false),
        ('shift_review', true),
      ]) {
        testWidgets(name, tags: ['golden'], (tester) async {
          final handle = tester.ensureSemantics();
          final shift = shiftedBook();
          await pumpReview(
            tester,
            shift.review,
            shift: shift,
            openScreen: open,
            dark: dark,
            textScale: 2,
            size: const Size(320, 900),
          );
          await check(tester, name);
          if (!open) {
            await tester.tap(find.byKey(shiftApplyKey));
            await tester.pumpAndSettle();
            await check(tester, 'shift_card_applied');
          }
          handle.dispose();
        });
      }
    });
  }

  test('the real composition: an EPUB with an interlude is linked; the check '
      'finds it, a refusal survives a restart', () async {
    final rig = await CompanionWiringRig.start();
    addTearDown(rig.close);
    await rig.launch();
    final repository = await rig.container.read(
      libraryRepositoryProvider.future,
    );
    var at = 0;
    final chapters = <NewBookChapter>[];
    for (final (i, p) in _paragraphs.indexed) {
      // Ten words a paragraph, twice; 2.5 words a second and an intro.
      final length = 20000 + p * 20 * 400;
      chapters.add(
        NewBookChapter(
          title: 'Chapter ${i + 1}',
          startMs: at,
          endMs: at += length,
        ),
      );
    }
    final book = await repository.createBook(
      NewBook(
        title: wiringEpubTitle,
        files: [NewBookFile(relativePath: 'a.mp3', durationMs: at)],
        chapters: chapters,
      ),
    );
    await rig.pickNext('Shift.epub', _shiftedEpub());
    final linked = rig.cardWhere(book.id, (s) => s is CardLinked);
    await rig.card.addFile(book.id);
    await linked;

    var matches = rig.container.read(chapterMatchReviewPortProvider);
    var port = rig.container.read(shiftSuggestionPortProvider);
    final loaded = (await matches.load(book.id)).snapshot!;
    final suggestion = await port.suggestion(book.id);
    expect((suggestion?.audio, suggestion?.text), (5, 5));
    final edit = await port.apply(book.id, suggestion!);
    expect(edit.snapshot.rows.map((r) => r.text), _moved);
    expect((await matches.undo(book.id, edit.undo)).rows, loaded.rows);

    await port.dismiss(book.id);
    await rig.relaunch();
    matches = rig.container.read(chapterMatchReviewPortProvider);
    port = rig.container.read(shiftSuggestionPortProvider);
    expect((await matches.load(book.id)).snapshot!.rows, loaded.rows);
    expect(await port.suggestion(book.id), isNull);
  });
}
