// The match summary on the Companion text card (task 3.8 of
// add-companion-texts): one summary line in the linked state, with the
// order-only wording, the no-chapters note and the dropped-matches notice;
// absent while computing, on failure and in every other state. Each variant
// is a fake value of [chapterMatchSummaryProvider]; the last case runs the
// real composition (EPUB linked to a book with chapters).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/companion_text_wiring_rig.dart';
import '../../theme/font_loader.dart';
import 'fake_card_port.dart';

const _sentenceHead = 'Dracula, Project Gutenberg, 1.1 MB';

const _linked = LinkedTextView(
  title: 'Dracula',
  formatLabel: 'EPUB',
  sourceLabel: 'Project Gutenberg',
  sizeLabel: '1.1 MB',
);

/// What the summary provider answers: a value, or an error when [error].
typedef _Answer = ({ChapterMatchSummary? value, bool error});

Future<void> _pump(
  WidgetTester tester,
  CompanionCardState state, {
  _Answer answer = (value: null, error: false),
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final port = FakeCardPort(state);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(port),
        companionTextReadProvider.overrideWithValue(null),
        shiftSuggestionProvider.overrideWith((ref, bookId) => null),
        chapterMatchSummaryProvider.overrideWith((ref, bookId) {
          if (answer.error) {
            return Stream<ChapterMatchSummary?>.error(
              StateError('matching failed'),
            );
          }
          return Stream.value(answer.value);
        }),
      ],
      child: MaterialApp(
        theme: GolpoTheme.dark(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: CompanionTextCard(bookId: 'b1'),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadGolpoFonts);

  group('linked card', () {
    testWidgets('plain: "N of M audio chapters matched" with its sentence', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '24 of 24 audio chapters matched',
          ),
          error: false,
        ),
      );
      expect(find.text('24 of 24 audio chapters matched'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          '$_sentenceHead, 24 of 24 audio chapters matched',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('to check: the count is words, read in the sentence', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '20 of 24 audio chapters matched, 3 to check',
          ),
          error: false,
        ),
      );
      expect(
        find.text('20 of 24 audio chapters matched, 3 to check'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '$_sentenceHead, 20 of 24 audio chapters matched, 3 to check',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('order only: says the matching used order', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '12 of 12 audio chapters matched (matched by order)',
          ),
          error: false,
        ),
      );
      expect(
        find.text('12 of 12 audio chapters matched (matched by order)'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '$_sentenceHead, 12 of 12 audio chapters matched (matched by order)',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('no chapters: the card says so, after the summary', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '0 of 1 audio chapters matched',
            notes: [CompanionCardText.noChapters],
          ),
          error: false,
        ),
      );
      expect(find.text('This audiobook has no chapters'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          '$_sentenceHead, 0 of 1 audio chapters matched. '
          'This audiobook has no chapters',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('dropped manual matches: one notice, read in the sentence', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '24 of 24 audio chapters matched',
            notes: ['2 manual matches were dropped'],
          ),
          error: false,
        ),
      );
      expect(find.text('2 manual matches were dropped'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          '$_sentenceHead, 24 of 24 audio chapters matched. '
          '2 manual matches were dropped',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('absent while computing (no value yet)', (tester) async {
      await _pump(tester, const CardLinked(_linked));
      expect(find.textContaining('audio chapters matched'), findsNothing);
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
    });

    testWidgets('absent on error; the card still works', (tester) async {
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (value: null, error: true),
      );
      expect(find.textContaining('audio chapters matched'), findsNothing);
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('200% text at 320 pt wraps and does not clip', (tester) async {
      await _pump(
        tester,
        const CardLinked(_linked),
        answer: (
          value: const ChapterMatchSummary(
            line: '20 of 24 audio chapters matched, 3 to check (matched by order)',
            notes: [CompanionCardText.noChapters],
          ),
          error: false,
        ),
        textScale: 2,
        size: const Size(320, 900),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('This audiobook has no chapters'), findsOneWidget);
    });
  });

  group('other states show no summary', () {
    const answer = (
      value: ChapterMatchSummary(line: '24 of 24 audio chapters matched'),
      error: false,
    );
    for (final (name, state) in [
      ('unlinked', const CardUnlinked()),
      ('converting', const CardConverting(fraction: 0.5)),
      ('downloading', const CardDownloading(fraction: 0.5)),
    ]) {
      testWidgets(name, (tester) async {
        await _pump(tester, state, answer: answer);
        expect(find.textContaining('audio chapters matched'), findsNothing);
      });
    }
  });

  test('the real composition: an EPUB linked to a book with chapters '
      'gets a real summary', () async {
    final rig = await CompanionWiringRig.start();
    addTearDown(rig.close);
    await rig.launch(realMatchSummary: true);
    final repository = await rig.container.read(
      libraryRepositoryProvider.future,
    );
    final book = await repository.createBook(
      const NewBook(
        title: wiringEpubTitle,
        files: [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
        chapters: [
          NewBookChapter(title: 'Chapter One', startMs: 0, endMs: 1800000),
          NewBookChapter(
            title: 'Chapter Two',
            startMs: 1800000,
            endMs: 3600000,
          ),
        ],
      ),
    );
    await addThroughCard(rig, book.id);
    // autoDispose: a listener keeps the provider alive while it computes.
    final sub = rig.container.listen(
      chapterMatchSummaryProvider(book.id),
      (_, _) {},
    );
    addTearDown(sub.close);
    final summary = await rig.container.read(
      chapterMatchSummaryProvider(book.id).future,
    );
    expect(summary?.line, '2 of 2 audio chapters matched');
    expect(summary?.notes, isEmpty);
  });
}
