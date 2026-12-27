// "Listen from this chapter", the unmatched text chapter note and the
// "Estimated position" toggle states (task 3.12): the action seeks through the
// engine's chapter navigation only, keeps the reader where it is, and every
// state says its reason in words.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/companion_text_wiring_rig.dart';
import '../../../support/follow_harness.dart';
import '../../../support/player_ui_harness.dart';

/// Opens the reader in text chapter [text] by the contents (so not following).
Future<void> _readChapter(WidgetTester tester, FollowRig f, int text) async {
  await f.rig.openContents(tester);
  final row = find.byKey(readerContentsRowKey(text));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find
        .descendant(
          of: find.byKey(readerContentsListKey),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.tap(row);
  await f.settle(tester);
}

void main() {
  group('Listen from this chapter', () {
    testWidgets('moves the audio by chapter navigation only, resumes '
        'following, keeps the reader and announces once', (tester) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(audio: 3);
      await f.pump(tester);
      await f.settle(tester);
      await _readChapter(tester, f, 5);
      expect(f.title(tester), 'Title 5');
      expect(followIndicatorText(tester), 'Estimated position, off');
      final label = tester.getSemantics(find.byKey(listenFromChapterKey));
      expect(label.label, 'Listen from this chapter, Chapter 6, Title 5');
      expect(
        tester.getSize(find.byKey(listenFromChapterKey)).height,
        greaterThanOrEqualTo(44),
      );
      f.rig.said.clear();
      final before = f.controller.location;
      f.source.loads.clear();

      await tester.tap(find.byKey(listenFromChapterKey));
      await f.settle(tester);

      expect(f.engine.chapterSeeks, [5]);
      expect(f.rig.said, ['Chapter 6 of 6, Audio 5']);
      expect(f.title(tester), 'Title 5');
      expect(f.controller.location, before, reason: 'no second jump');
      expect(f.source.loads, isEmpty);
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      expect(
        find.byKey(listenFromChapterKey),
        findsNothing,
        reason: 'already there now',
      );
      expect(
        f.container
            .read(textFollowControllerProvider('book-1'))
            .state
            .following,
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('is not offered for the chapter being played', (tester) async {
      final f = FollowRig(audio: 2);
      await f.pump(tester);
      await f.settle(tester);
      expect(f.title(tester), 'Title 2');
      expect(find.byKey(listenFromChapterKey), findsNothing);
      expect(f.noAudioNote(tester), isNull);
    });

    testWidgets('is not offered while the playing chapter is unknown', (
      tester,
    ) async {
      final f = FollowRig();
      await f.pump(tester);
      await f.settle(tester);
      f.audio(null);
      await f.settle(tester);
      expect(find.byKey(listenFromChapterKey), findsNothing);
    });

    testWidgets('does nothing when the engine holds another book', (
      tester,
    ) async {
      final f = FollowRig(audio: 3, engineBook: 'other');
      await f.pump(tester);
      await f.settle(tester);
      await _readChapter(tester, f, 5);
      await tester.tap(find.byKey(listenFromChapterKey));
      await f.settle(tester);
      expect(f.engine.chapterSeeks, isEmpty);
      expect(followIndicatorText(tester), 'Estimated position, off');
    });

    testWidgets('a text chapter with no audio shows the note and no action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: [0, 1, 2, 3, null, 5], audio: 1);
      await f.pump(tester);
      await f.settle(tester);
      await _readChapter(tester, f, 4);
      expect(f.title(tester), 'Title 4');
      expect(find.byKey(listenFromChapterKey), findsNothing);
      expect(f.noAudioNote(tester), 'No matching audio chapter');
      expect(
        tester.getSemantics(find.byKey(noAudioNoteKey)).label,
        'No matching audio chapter',
      );
      // It stays readable.
      expect(f.controller.location!.chapterIndex, 4);
      handle.dispose();
    });

    testWidgets('with no matches at all one notice says so (task 2.31)', (
      tester,
    ) async {
      final f = FollowRig(matches: [null, null, null], audio: 0);
      await f.pump(tester);
      await f.settle(tester);
      // Neither the audio nor the text chapter has a match: the red position
      // button, explained once, is the one notice, not three.
      expect(
        followIndicatorText(tester),
        'No matching text for this audio chapter',
      );
      expect(f.noAudioNote(tester), isNull);
      expect(find.byKey(passingMessageKey), findsOneWidget);
      await tester.pump(passingMessageTime);
      expect(find.byKey(passingMessageKey), findsNothing);
      expect(find.byKey(listenFromChapterKey), findsNothing);
    });

    testWidgets('an uncertain match is offered like a confident one', (
      tester,
    ) async {
      // Uncertain rows are plain matches to the follow machine (the match
      // card carries the "to check" note).
      final f = FollowRig(matches: [0, 1, 2, 3, 4, 5], audio: 0);
      await f.pump(tester);
      await f.settle(tester);
      await _readChapter(tester, f, 3);
      expect(find.byKey(listenFromChapterKey), findsOneWidget);
    });

    testWidgets('the follow toggle states: off, on, disabled with a reason', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final f = FollowRig(matches: [0, 1, 2, null, 4, 5], audio: 1);
      await f.pump(tester);
      await f.settle(tester);
      var node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'Following the audio chapter, on');
      await _readChapter(tester, f, 5);
      node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'Estimated position, off');
      await tester.tap(find.byKey(followIndicatorKey));
      await f.settle(tester);
      expect(f.title(tester), 'Title 1');
      expect(followIndicatorText(tester), 'Following the audio chapter, on');
      f.audio(3);
      await f.settle(tester);
      node = tester.getSemantics(find.byKey(followIndicatorKey));
      expect(node.label, 'No matching text for this audio chapter');
      expect(node.flagsCollection.isEnabled.name, 'isFalse');
      expect(f.engine.chapterSeeks, isEmpty);
      handle.dispose();
    });
  });

  group('layout', () {
    testWidgets('200% text at 320 points fits the square slot with every '
        'strip showing', (tester) async {
      final f = FollowRig(
        size: const Size(320, 320),
        textScale: 2,
        matches: [0, 1, 2, null, 4, 5],
        audio: 3,
      );
      await f.pump(tester);
      await f.settle(tester);
      expect(tester.takeException(), isNull);
      await f.userDrag(tester);
      await f.controller.jumpTo(const TextLocation(chapterIndex: 5));
      await f.settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(listenFromChapterKey), findsOneWidget);
      expect(
        tester.getSize(find.byKey(listenFromChapterKey)).width,
        lessThanOrEqualTo(320),
      );
    });

    for (final dark in [true, false]) {
      final name = dark ? 'dark' : 'light';
      for (final state in ['listen', 'no_audio']) {
        testWidgets('golden: $state, $name', (tester) async {
          final f = FollowRig(
            dark: dark,
            matches: [0, 1, 2, 3, null, 5],
            audio: 1,
          );
          await f.pump(tester);
          await f.settle(tester);
          await _readChapter(tester, f, state == 'listen' ? 5 : 4);
          await tester.pump(const Duration(seconds: 1));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/follow_actions_${state}_$name.png'),
          );
        }, tags: ['golden']);
      }
    }
  });

  group('on the real composition', () {
    testWidgets('the real matcher gives the reverse lookup the action uses', (
      tester,
    ) async {
      final rig = await tester.runAsync(CompanionWiringRig.start);
      addTearDown(() => tester.runAsync(rig!.close));
      await tester.runAsync(() => rig!.launch());
      final repository = await tester.runAsync(
        () => rig!.container.read(libraryRepositoryProvider.future),
      );
      final bookId = (await tester.runAsync(
        () => repository!.createBook(
          const NewBook(
            title: 'Wiring',
            files: [
              NewBookFile(relativePath: 'one.mp3', durationMs: 60000),
              NewBookFile(relativePath: 'two.mp3', durationMs: 60000),
            ],
          ),
        ),
      ))!.id;
      await tester.runAsync(() => addThroughCard(rig!, bookId));
      final result = await tester.runAsync(
        () => rig!.composition.chapterMatcher.ensure(bookId),
      );
      final matches = FollowMatches.fromRows(result!.snapshot!.rows);
      expect(matches.audioFor(1), 1);
      final offer = listenFromOffer(shown: 1, playing: 0, matches: matches);
      expect(offer, isA<ListenFromAction>());
      expect((offer as ListenFromAction).audioChapter, 1);
    });
  });

  group('the real port', () {
    testWidgets('goes through the engine chapter navigation and keeps the '
        'play state', (tester) async {
      playerScenario.chapterCount = 6;
      await ensureBookLoaded(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      final engine = container.read(playbackEngineProvider).requireValue;
      final port = container.read(listenFromPortProvider);
      final paused = !engine.state.isPlaying;
      expect(await port.loadedBookId(), engine.state.bookId);
      final text = await port.seekToChapter(4);
      await settlePlayer(tester);
      expect(engine.state.chapterIndex, 4);
      expect(engine.state.positionInChapter, Duration.zero);
      expect(engine.state.isPlaying, !paused);
      expect(text, startsWith('Chapter 5 of 6'));
    });
  });
}
