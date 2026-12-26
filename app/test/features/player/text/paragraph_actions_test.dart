// The paragraph action sheet (add-companion-texts task 3.22): a tap opens it
// without a long-press, links and selection keep working, "I'm hearing this"
// stores a correction point through the real stores and the estimate follows
// by itself, and "Listen from about here" moves the audio through the
// engine's position API only, keeping the play or pause state.
//
// Goldens (macOS-recorded) are regenerated from `app/` with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/text/paragraph_actions_test.dart
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/auto_scroll_harness.dart';
import '../../../support/paragraph_actions_harness.dart';
import 'reader_fixtures.dart';

const _minute = 60000;

/// A widget test that fails after 40 seconds instead of hanging.
void _test(
  String name,
  Future<void> Function(WidgetTester tester) body, {
  List<String>? tags,
}) => testWidgets(
  name,
  body,
  tags: tags,
  timeout: const Timeout(Duration(seconds: 40)),
);

Finder _para(int c, int b) =>
    find.textContaining('C${c}P$b ', findRichText: true);

Future<FollowRig> _open(
  WidgetTester tester, {
  bool playing = false,
  int audio = 1,
  int positionMs = 5 * _minute,
  int durationMs = 40 * _minute,
  List<int?>? matches,
  bool wholeBook = false,
  Size size = const Size(360, 640),
  double textScale = 1,
  bool dark = true,
}) async {
  final db = await linkedLibrary(tester, wholeBook: wholeBook);
  final f = FollowRig(
    estimates: true,
    db: db,
    audio: audio,
    matches: matches,
    playing: playing,
    positionMs: positionMs,
    durationMs: durationMs,
    size: size,
    textScale: textScale,
    dark: dark,
    origin: wholeBook
        ? AudioChapterOrigin.wholeBook
        : AudioChapterOrigin.metadata,
  );
  await f.pump(tester);
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
  return f;
}

Future<void> _tapPara(WidgetTester tester, FollowRig f, int c, int b) async {
  await tester.tap(_para(c, b));
  await settleWithDb(tester, f);
}

Future<List<TextCorrectionPoint>> _points(
  WidgetTester tester,
  FollowRig f,
  int audio,
) => driven(
  tester,
  () => CorrectionPointStore(f.db!).pointsFor('book-1', audio),
);

/// The estimate of audio chapter 1 as the stores give it now.
Future<ChapterEstimate> _estimate(WidgetTester tester, FollowRig f) async {
  final index = await f.indexed.wordIndex();
  return driven(
    tester,
    () => ChapterEstimateSource(f.db!).estimate(
      bookId: 'book-1',
      audioChapter: 1,
      index: index,
      origin: AudioChapterOrigin.metadata,
      durationMs: 40 * _minute,
      textChapter: 1,
    ),
  );
}

void main() {
  group('tap, links, selection and drag', () {
    _test('a tap opens the sheet for that paragraph with an excerpt', (
      tester,
    ) async {
      final f = await _open(tester);
      final b = f.estimatedBlock + 2;
      await _tapPara(tester, f, 1, b);
      expect(find.byKey(readerHearingThisKey), findsOneWidget);
      expect(find.byKey(readerListenFromHereKey), findsOneWidget);
      expect(find.text(hearingThisLabel), findsOneWidget);
      expect(find.text(listenFromHereLabel), findsOneWidget);
      final excerpt = tester.widget<Text>(find.byKey(paragraphExcerptKey));
      expect(excerpt.data, startsWith('C1P$b the quick brown fox'));
      for (final key in [readerHearingThisKey, readerListenFromHereKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      await tester.tapAt(const Offset(180, 20));
      await settleWithDb(tester, f);
      expect(find.byKey(readerHearingThisKey), findsNothing);
      expect(await _points(tester, f, 1), isEmpty);
      expect(f.paragraphPort.seeks, isEmpty);
    });

    _test('a tap on a link opens the confirmation, never the sheet', (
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
    });

    _test('a selection keeps the sheet closed, also for the tap that '
        'ends it, and a drag never opens it', (tester) async {
      final rig = ReaderRig(FakeReaderSource(plainChapters(1, 12)));
      await rig.pump(tester);
      await tester.longPress(find.textContaining('C0P1 ', findRichText: true));
      await rig.settle(tester);
      expect(find.byKey(readerHearingThisKey), findsNothing);
      await tester.tap(find.textContaining('C0P2 ', findRichText: true));
      await rig.settle(tester);
      expect(
        find.byKey(readerHearingThisKey),
        findsNothing,
        reason: 'the tap that ends a selection is not a paragraph tap',
      );
      await tester.tap(find.textContaining('C0P3 ', findRichText: true));
      await rig.settle(tester);
      expect(find.byKey(readerHearingThisKey), findsOneWidget);
      await tester.tapAt(const Offset(180, 20));
      await rig.settle(tester);
      await tester.drag(
        find.textContaining('C0P4 ', findRichText: true),
        const Offset(0, -120),
      );
      await rig.settle(tester);
      expect(find.byKey(readerHearingThisKey), findsNothing);
    });
  });

  group("I'm hearing this", () {
    _test('stores the point at the playback position for the first '
        'word and the marker moves there by itself', (tester) async {
      final f = await _open(tester, playing: true);
      final b = f.estimatedBlock + 2;
      expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
      await _tapPara(tester, f, 1, b);
      await tester.tap(find.byKey(readerHearingThisKey));
      await settleWithDb(tester, f);
      final points = await _points(tester, f, 1);
      expect(points, hasLength(1));
      expect(points.single.audioMs, 5 * _minute);
      final estimate = await _estimate(tester, f);
      expect(points.single.wordOffset, estimate.firstWordOfBlock(1, b));
      expect(points.single.textBlock, b);
      expect(f.markerBlock(tester), f.global(1, b));
      expect(f.rig.said, contains(hearingMarked));
      expect(find.text(hearingMarked), findsOneWidget);
      expect(f.paragraphPort.seeks, isEmpty);
    });

    _test('is off, with its reason, for a paragraph of another chapter', (
      tester,
    ) async {
      final f = await _open(tester);
      await f.readChapter(tester, 3);
      await _tapPara(tester, f, 3, 1);
      final tile = tester.widget<ListTile>(find.byKey(readerHearingThisKey));
      expect(tile.enabled, isFalse);
      expect(
        find.descendant(
          of: find.byKey(readerHearingThisKey),
          matching: find.text(hearingOtherChapter),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(readerHearingThisKey));
      await settleWithDb(tester, f);
      expect(find.byKey(readerHearingThisKey), findsOneWidget);
      expect(await _points(tester, f, 3), isEmpty);
      expect(await _points(tester, f, 1), isEmpty);
    });

    _test('is off, with its reason, in a very short chapter', (tester) async {
      final f = await _open(tester, durationMs: 20000, positionMs: 5000);
      await _tapPara(tester, f, 1, 1);
      expect(
        find.descendant(
          of: find.byKey(readerHearingThisKey),
          matching: find.text(hearingTooShort),
        ),
        findsOneWidget,
      );
    });

    _test('is off when another book is the one playing', (tester) async {
      final db = await linkedLibrary(tester);
      final f = FollowRig(db: db, audio: 1, estimates: false);
      await f.pump(tester);
      unmountAtEnd(tester);
      await settleWithDb(tester, f);
      await _tapPara(tester, f, 1, 1);
      expect(
        find.descendant(
          of: find.byKey(readerHearingThisKey),
          matching: find.text(hearingNeedsPlayback),
        ),
        findsOneWidget,
      );
    });

    _test('a correction in a whole-book audiobook is chapter 0', (
      tester,
    ) async {
      final f = await _open(
        tester,
        wholeBook: true,
        audio: 0,
        durationMs: 240 * _minute,
        positionMs: 10 * _minute,
      );
      await f.readChapter(tester, 0);
      await _tapPara(tester, f, 0, 1);
      await tester.tap(find.byKey(readerHearingThisKey));
      await settleWithDb(tester, f);
      final points = await _points(tester, f, 0);
      expect(points, hasLength(1));
      expect(points.single.audioMs, 10 * _minute);
    });
  });

  group('Listen from about here', () {
    _test('seeks by position, stays paused and lands there once', (
      tester,
    ) async {
      final f = await _open(tester);
      final b = f.estimatedBlock + 2;
      await _tapPara(tester, f, 1, b);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      final estimate = await _estimate(tester, f);
      expect(f.paragraphPort.seeks, [(1, estimate.msOfBlock(1, b))]);
      expect(f.engine.chapterSeeks, isEmpty);
      expect(f.playing, isFalse);
      expect(f.markerBlock(tester), f.global(1, b));
      expect(
        f.container
            .read(textFollowControllerProvider('book-1'))
            .state
            .following,
        isTrue,
      );
      expect(f.rig.said, contains(listenAnnouncement));
    });

    _test('keeps playing when it was playing', (tester) async {
      final f = await _open(tester, playing: true);
      await _tapPara(tester, f, 1, f.estimatedBlock + 2);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      expect(f.paragraphPort.seeks, hasLength(1));
      expect(f.playing, isTrue);
    });

    _test('switches to the matched audio chapter of another text '
        'chapter', (tester) async {
      final f = await _open(tester, matches: [0, 1, 2, 3, 4, 5]);
      await f.readChapter(tester, 3);
      await _tapPara(tester, f, 3, 1);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      expect(f.paragraphPort.seeks, hasLength(1));
      expect(f.paragraphPort.seeks.single.$1, 3);
      expect(f.audioChapter, 3);
      expect(f.playing, isFalse);
    });

    _test('the text does not go to the old place while the audio is on its '
        'way (TXT-501)', (tester) async {
      final f = await _open(tester, playing: true);
      await f.readChapter(tester, 1);
      await f.controller.jumpTo(
        const TextLocation(chapterIndex: 1, blockIndex: 25),
      );
      await settleWithDb(tester, f);
      final there = f.offset(tester);
      final seek = Completer<void>();
      f.paragraphPort.seekTakes = seek.future;
      await _tapPara(tester, f, 1, 26);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      await f.tick(tester, 4);
      expect(f.paragraphPort.seeks, hasLength(1));
      expect(f.offset(tester), there);
      seek.complete();
      await settleWithDb(tester, f);
      await f.tick(tester, 2);
      expect(f.markerBlock(tester), f.global(1, 26));
    });

    _test('is not offered for a text chapter with no audio match', (
      tester,
    ) async {
      final f = await _open(tester, matches: [0, 1, 2, 3, null, 5]);
      await f.readChapter(tester, 4);
      await _tapPara(tester, f, 4, 1);
      expect(find.byKey(readerListenFromHereKey), findsNothing);
      expect(find.byKey(readerHearingThisKey), findsOneWidget);
      expect(f.paragraphPort.seeks, isEmpty);
    });

    _test('does nothing when the engine holds another book', (tester) async {
      final db = await linkedLibrary(tester);
      final f = FollowRig(
        db: db,
        audio: 1,
        estimates: true,
        engineBook: 'other',
      );
      await f.pump(tester);
      unmountAtEnd(tester);
      await settleWithDb(tester, f);
      await _tapPara(tester, f, 1, f.estimatedBlock + 2);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      expect(f.paragraphPort.seeks, isEmpty);
    });

    _test('a very short chapter seeks to its start', (tester) async {
      final f = await _open(tester, durationMs: 20000, positionMs: 5000);
      await _tapPara(tester, f, 1, 1);
      await tester.tap(find.byKey(readerListenFromHereKey));
      await settleWithDb(tester, f);
      expect(f.paragraphPort.seeks, [(1, 0)]);
    });
  });

  group('layout and goldens', () {
    _test('200 percent text at 320 pt fits and the targets hold', (
      tester,
    ) async {
      final f = await _open(tester, size: const Size(320, 640), textScale: 2);
      await _tapPara(tester, f, 1, f.estimatedBlock + 1);
      expect(tester.takeException(), isNull);
      for (final key in [readerHearingThisKey, readerListenFromHereKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester.getRect(find.byKey(key)).right,
          lessThanOrEqualTo(320.01),
        );
      }
    });

    for (final dark in [true, false]) {
      final name = dark ? 'dark' : 'light';
      _test('golden: the sheet, $name', (tester) async {
        final f = await _open(tester, dark: dark);
        await _tapPara(tester, f, 1, f.estimatedBlock + 2);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/paragraph_actions_$name.png'),
        );
      }, tags: ['golden']);
    }
  });
}
