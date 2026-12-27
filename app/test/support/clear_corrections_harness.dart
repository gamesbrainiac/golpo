// Helpers for the "Clear corrections" tests and their BDD steps
// (add-companion-texts task 3.23): a reader over the real stores with
// correction points already stored.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/companion_text/fake_card_port.dart';
import 'auto_scroll_harness.dart';
import 'paragraph_actions_harness.dart';

const minuteMs = 60000;

/// The stored points of [audio] now.
Future<List<TextCorrectionPoint>> storedPoints(
  WidgetTester tester,
  FollowRig f,
  int audio,
) => driven(
  tester,
  () => CorrectionPointStore(f.db!).pointsFor('book-1', audio),
);

/// The stored places found by listening of [audio] now.
Future<List<TextCorrectionPoint>> storedHeardPoints(
  WidgetTester tester,
  FollowRig f,
  int audio,
) => driven(tester, () => HeardPointStore(f.db!).pointsFor('book-1', audio));

/// Stores a point of audio chapter [audio] (audio at [audioMs], counted
/// word [word], in block [block]) straight into the table.
Future<void> seedPoint(
  WidgetTester tester,
  FollowRig f, {
  required int audio,
  required int audioMs,
  required int block,
  required int word,
}) => driven(
  tester,
  () => f.db!
      .into(f.db!.textCorrectionPoints)
      .insert(
        TextCorrectionPointsCompanion.insert(
          bookId: 'book-1',
          audioChapterId: audioChapterIdOf(audio),
          audioMs: audioMs,
          textBlock: block,
          wordOffset: word,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ),
);

/// Opens a reader on audio chapter 1 (matched to text chapter 1) with the
/// real stores and no points.
Future<FollowRig> openClearRig(
  WidgetTester tester, {
  bool wholeBook = false,
  bool? estimateOn,
  bool playing = false,
  Size size = const Size(360, 640),
  double textScale = 1,
  int durationMs = 40 * minuteMs,
}) async {
  final db = await linkedLibrary(tester, wholeBook: estimateOn ?? wholeBook);
  final f = FollowRig(
    estimates: true,
    db: db,
    audio: wholeBook ? 0 : 1,
    playing: playing,
    positionMs: 5 * minuteMs,
    durationMs: durationMs,
    size: size,
    textScale: textScale,
    origin: wholeBook
        ? AudioChapterOrigin.wholeBook
        : AudioChapterOrigin.metadata,
  );
  await f.pump(tester);
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
  return f;
}

/// Gives audio chapter 1 two points that put the estimate at block 6
/// and audio chapter 2 one point.
Future<void> seedThreePoints(WidgetTester tester, FollowRig f) async {
  final index = await f.indexed.wordIndex();
  final estimate = await driven(
    tester,
    () => ChapterEstimateSource(f.db!).estimate(
      bookId: 'book-1',
      audioChapter: 1,
      index: index,
      origin: AudioChapterOrigin.metadata,
      durationMs: 40 * minuteMs,
      textChapter: 1,
    ),
  );
  await seedPoint(
    tester,
    f,
    audio: 1,
    audioMs: 5 * minuteMs,
    block: 6,
    word: estimate.firstWordOfBlock(1, 6),
  );
  await seedPoint(
    tester,
    f,
    audio: 1,
    audioMs: 30 * minuteMs,
    block: 38,
    word: estimate.firstWordOfBlock(1, 38),
  );
  await seedPoint(
    tester,
    f,
    audio: 2,
    audioMs: 5 * minuteMs,
    block: 4,
    word: 4,
  );
  await settleWithDb(tester, f);
}

/// Taps paragraph [b] of text chapter [c] and waits for its sheet.
Future<void> tapParagraph(
  WidgetTester tester,
  FollowRig f,
  int c,
  int b,
) async {
  await tester.tap(find.textContaining('C${c}P$b ', findRichText: true));
  await settleWithDb(tester, f);
}

/// Taps the sheet action [key], then settles.
Future<void> chooseAction(WidgetTester tester, FollowRig f, Key key) async {
  await tester.tap(find.byKey(key));
  await settleWithDb(tester, f);
}

/// The two clear actions of the sheet, for tests that look at both.
const clearKeys = [readerClearChapterKey, readerClearBookKey];

/// The Companion text card of a linked text, over fakes: [noChapters]
/// says whether the audiobook is one file without chapters; every switch
/// change is added to [sets]. Returns the stream the stored flag arrives on.
Future<StreamController<bool>> pumpNoChaptersCard(
  WidgetTester tester, {
  required bool noChapters,
  required List<(String, bool)> sets,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final flag = StreamController<bool>.broadcast();
  addTearDown(flag.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(
          FakeCardPort(
            CardLinked(
              LinkedTextView(
                title: 'Dracula',
                formatLabel: 'EPUB',
                sourceLabel: 'Added from this device',
                sizeLabel: '1.1 MB',
                matchSummary: '27 text chapters',
                matchNotes: noChapters
                    ? const [CompanionCardText.noChapters]
                    : const [],
                noChapters: noChapters,
              ),
            ),
          ),
        ),
        companionTextReadProvider.overrideWithValue(null),
        chapterMatchSummaryProvider.overrideWith(
          (ref, id) => Stream<ChapterMatchSummary?>.value(null),
        ),
        wholeBookEstimateProvider.overrideWith((ref, id) async* {
          yield false;
          yield* flag.stream;
        }),
        setWholeBookEstimateProvider.overrideWithValue((
          bookId, {
          required on,
        }) async {
          sets.add((bookId, on));
          flag.add(on);
        }),
      ],
      child: MaterialApp(
        theme: GolpoTheme.dark(),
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
  return flag;
}

/// The state the no-chapters scenario passes from its steps to the next.
class NoChaptersScenario {
  /// The switch changes the card reported.
  final sets = <(String, bool)>[];
}

NoChaptersScenario? _noChapters;

/// The no-chapters scenario of this test (fresh per test).
NoChaptersScenario get noChaptersScenario {
  if (_noChapters == null) addTearDown(() => _noChapters = null);
  return _noChapters ??= NoChaptersScenario();
}

FollowRig? _clearRig;

/// The reader the "Clear corrections" scenario opened.
FollowRig get clearRig => _clearRig!;

/// Opens a reader whose book has points in two chapters and keeps it as
/// [clearRig].
Future<FollowRig> openClearScenario(WidgetTester tester) async {
  final f = await openClearRig(tester);
  addTearDown(() => _clearRig = null);
  _clearRig = f;
  await seedThreePoints(tester, f);
  return f;
}

/// Opens a reader whose audio chapter 1 has one point of the user and two
/// places found by listening, and keeps it as [clearRig]. The marker follows
/// one found by listening: it is at the audio position.
Future<FollowRig> openBothKindsScenario(WidgetTester tester) async {
  final f = await openClearRig(tester);
  addTearDown(() => _clearRig = null);
  _clearRig = f;
  final index = (await f.indexed.wordIndex())!;
  final chapter = index.chapters[1];
  int firstWord(int block) => chapter.startOfBlock(block) + 1;
  await seedPoint(
    tester,
    f,
    audio: 1,
    audioMs: 30 * minuteMs,
    block: 38,
    word: firstWord(38),
  );
  for (final (minute, block) in [(5, 7), (12, 20)]) {
    final out = await driven(
      tester,
      () => HeardPointStore(f.db!).add(
        bookId: 'book-1',
        audioChapter: 1,
        audioMs: minute * minuteMs,
        word: firstWord(block),
        chapter: chapter,
        durationMs: 40 * minuteMs,
      ),
    );
    expect(out.status, HeardPointStatus.stored);
  }
  await settleWithDb(tester, f);
  expect(f.markerBlock(tester), f.global(1, 7));
  return f;
}
