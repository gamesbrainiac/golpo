// Reading a summary aloud from the Recap tab (add-book-summaries task 4.1,
// design D10 and D13). When the book goes on is tested in golpo_core
// (`read_aloud_test.dart`); here it is the buttons, the words and what leaves
// the player.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../../support/player_ui_harness.dart';
import '../../../support/recap_harness.dart';

void main() {
  bool isPlaying(WidgetTester tester) => appEngine(tester).state.isPlaying;

  /// The tab with a story, while the book plays.
  Future<RecapWorld> openStory(WidgetTester tester) async {
    final world = await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    await appEngine(tester).play();
    await settleRecap(tester);
    expect(isPlaying(tester), isTrue);
    return world;
  }

  void expectReading(WidgetTester tester, {required bool on}) {
    expect(recapWorld.voice.isSpeaking, on);
    expect(find.text(recapReadAloudStop), on ? findsOneWidget : findsNothing);
    expect(find.text(recapReadAloud), on ? findsNothing : findsOneWidget);
  }

  testWidgets('the story is read whole, and the book goes on', (tester) async {
    final world = await openStory(tester);
    expectReading(tester, on: false);
    await tapRecap(tester, recapReadAloudKey);
    expectReading(tester, on: true);
    expect(isPlaying(tester), isFalse);
    expect(world.voice.spoken.single.pieces, speechPieces(recapStoryText));
    expect(world.voice.spoken.single.language, 'en-GB');
    world.voice.end();
    await settleRecap(tester);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isTrue);
  });

  testWidgets('the same button stops it, in the list and on the page', (
    tester,
  ) async {
    await openStory(tester);
    await tapRecap(tester, recapReadAloudKey);
    await tapRecap(tester, recapReadAloudKey);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isTrue);
    await tapRecap(tester, recapReadAloudKey);
    await tapRecap(tester, recapReadAllKey);
    expectReading(tester, on: true);
    await tapRecap(tester, recapBackKey);
    expectReading(tester, on: true);
    await tapRecap(tester, recapReadAllKey);
    await tapRecap(tester, recapReadAloudKey);
    expectReading(tester, on: false);
  });

  testWidgets('a chapter and a name are read too, until their page is closed', (
    tester,
  ) async {
    final world = await openStory(tester);
    await tapRecap(tester, recapChapterKey(1));
    await tapRecap(tester, recapReadAloudKey);
    expect(world.voice.spoken.single.pieces, ['What happens in c2p1.']);
    await tapRecap(tester, recapBackKey);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isTrue);
    recapWorld.chapters[0][3] = 'Here Ben Gunn came.';
    await askRecapName(tester, 'Ben Gunn');
    await tapRecap(tester, recapReadAloudKey);
    expectReading(tester, on: true);
    expect(world.voice.spoken, hasLength(2));
  });

  testWidgets('play stops the voice', (tester) async {
    await openStory(tester);
    await tapRecap(tester, recapReadAloudKey);
    await tapRecap(tester, playerPlayPauseKey);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isTrue);
  });

  testWidgets('a pause from outside is silence', (tester) async {
    await openStory(tester);
    await tapRecap(tester, recapReadAloudKey);
    final reader = appContainer(tester).read(recapReadingProvider.notifier);
    expect(reader.silence(), isTrue);
    await settleRecap(tester);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isFalse);
    expect(reader.silence(), isFalse);
  });

  testWidgets('it goes on under Cover, and ends with the player', (
    tester,
  ) async {
    final world = await openStory(tester);
    await tapRecap(tester, recapReadAloudKey);
    await tapRecap(tester, playerTabCoverKey);
    expect(world.voice.isSpeaking, isTrue);
    await tapRecap(tester, playerCloseKey);
    expect(find.byType(FullScreenPlayer), findsNothing);
    expect(world.voice.isSpeaking, isFalse);
    expect(isPlaying(tester), isTrue);
    await tapRecap(tester, miniPlayerOpenKey);
    await openRecapTab(tester);
    expectReading(tester, on: false);
  });

  for (final (outcome, words) in [
    (
      VoiceOutcome.noVoice,
      'has no voice for the language of this summary '
          '("en-GB")',
    ),
    (VoiceOutcome.failed, 'did not work'),
  ]) {
    testWidgets('${outcome.name} is told, and can be tried again', (
      tester,
    ) async {
      final world = await openStory(tester);
      await tapRecap(tester, recapReadAloudKey);
      world.voice.end(outcome);
      await settleRecap(tester);
      expect(recapWords(tester, recapVoiceKey), contains(words));
      expect(isPlaying(tester), isTrue);
      // It belongs to this summary alone.
      await tapRecap(tester, recapChapterKey(1));
      expect(find.byKey(recapVoiceKey), findsNothing);
      await tapRecap(tester, recapBackKey);
      await tapRecap(tester, recapReadAloudKey);
      expect(find.byKey(recapVoiceKey), findsNothing);
      expectReading(tester, on: true);
    });
  }

  for (final tab in [playerTabRecapKey, playerTabCoverKey]) {
    testWidgets('the voice stops when the text is removed, under $tab', (
      tester,
    ) async {
      final world = await openStory(tester);
      await tapRecap(tester, recapReadAloudKey);
      await tapRecap(tester, tab);
      expect(world.voice.isSpeaking, isTrue);
      await world.removeText();
      await settleRecap(tester);
      expect(world.voice.isSpeaking, isFalse);
      expect(isPlaying(tester), isTrue);
    });
  }

  testWidgets('the voice stops when its summary is no longer shown', (
    tester,
  ) async {
    final world = await openStory(tester);
    await tapRecap(tester, recapReadAloudKey);
    await world.store.remove(world.bookId, const SummarySubject.storySoFar());
    appContainer(tester).invalidate(recapProvider(world.bookId));
    await settleRecap(tester);
    expect(find.byKey(recapReadAloudKey), findsNothing);
    expect(world.voice.isSpeaking, isFalse);
    expect(isPlaying(tester), isTrue);
  });

  testWidgets('"Make it again" stops the voice, for this summary only', (
    tester,
  ) async {
    final world = await openStory(tester);
    await tapRecap(tester, recapReadAllKey);
    await tapRecap(tester, recapReadAloudKey);
    final answer = Completer<String>();
    world.reply = (_) => answer.future;
    await tapRecap(tester, recapAgainKey);
    expectReading(tester, on: false);
    expect(isPlaying(tester), isTrue);
    // The old one can still be read while the new one is made.
    await tapRecap(tester, recapReadAloudKey);
    expectReading(tester, on: true);
    answer.complete('New.');
    await settleRecap(tester);
    expectReading(tester, on: true);
  });

  test('no message holds more than the language', () {
    for (final problem in ReadAloudProblem.values) {
      expect(recapVoiceText(problem, null), isNot(contains('null')));
    }
  });
}
