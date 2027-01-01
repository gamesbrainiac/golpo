// The Recap tab (add-book-summaries task 3.5, design D13 to D17): when it is
// there, what it lists, how a summary is made and opened, what happens when it
// is left, and what it says when there is none.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/library_harness.dart';
import '../../../support/player_harness.dart';
import '../../../support/player_text_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../support/recap_harness.dart';

const _story = SummarySubject.storySoFar();

void main() {
  double top(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dy;

  /// A request that waits until it is completed.
  Completer<String> holdAnswers() {
    final answer = Completer<String>();
    recapWorld.reply = (_) => answer.future;
    return answer;
  }

  Future<List<SummarySubject>> stored() async => [
    for (final s in await recapWorld.store.all(recapWorld.bookId)) s.subject,
  ];

  group('the tab', () {
    testWidgets('is not there without a server', (tester) async {
      await openRecapPlayer(tester, server: false);
      expect(find.byKey(playerTabRecapKey), findsNothing);
      expect(find.byKey(playerTabTextKey), findsOneWidget);
      expect(recapWorld.secure.items, isEmpty);
      expect(recapWorld.secure.journal, isEmpty, reason: 'left alone');
    });

    testWidgets('is not there without a book that has a text or a server', (
      tester,
    ) async {
      await openRecapPlayer(tester, server: false, text: false);
      expect(find.byKey(playerTabSwitchKey), findsNothing);
    });

    testWidgets('stands beside Cover and Text, and comes and goes with the '
        'server', (tester) async {
      await openRecapPlayer(tester);
      final x = [
        for (final key in [
          playerTabCoverKey,
          playerTabTextKey,
          playerTabRecapKey,
        ])
          tester.getTopLeft(find.byKey(key)).dx,
      ];
      expect(x, orderedEquals([...x]..sort()));
      expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');
      await openRecapTab(tester);
      expect(tabLabel(tester, playerTabRecapKey), 'Recap, selected');
      expect(find.byKey(recapListKey), findsOneWidget);
      // The controls of the player stay.
      for (final key in [
        playerPlayPauseKey,
        playerChapterButtonKey,
        playerSpeedKey,
        playerQueueKey,
      ]) {
        expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
      }
      await appContainer(tester)
          .read(aiServerProvider.notifier)
          .remove(firstAiSourceId);
      await settleRecap(tester);
      expect(find.byKey(playerTabRecapKey), findsNothing);
      expect(find.byKey(playerCoverKey), findsOneWidget);
    });

    testWidgets('is remembered, also when the text goes', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await recapWorld.removeText();
      setLinked(false);
      await settleRecap(tester);
      expect(find.byKey(playerTabTextKey), findsNothing);
      expect(tabLabel(tester, playerTabRecapKey), 'Recap, selected');
      expect(recapWords(tester, recapMessageKey), contains('has none yet'));
      expect(
        await DriftSettingsStore(testLibrary.db)
            .getString(PlayerTabStore.keyOf(recapWorld.bookId)),
        'recap',
      );
    });

    testWidgets('leaves the text where it was read', (tester) async {
      await openRecapPlayer(tester);
      await tapRecap(tester, playerTabTextKey);
      expect(readerShowing, isTrue);
      await openRecapTab(tester);
      expect(readerShowing, isFalse);
      await tapRecap(tester, playerTabTextKey);
      expect(readerShowing, isTrue);
      expect(playerTextScenario.opens, 1);
    });
  });

  group('the list', () {
    testWidgets('has the story, the names and the chapters, newest first', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      final order = [
        find.text(recapStoryTitle),
        find.text(recapNamesTitle),
        find.text(recapChaptersTitle),
        for (final i in [2, 1, 0]) find.byKey(recapChapterKey(i)),
      ];
      await tester.ensureVisible(order.last);
      await tester.pump();
      final tops = [for (final f in order) top(tester, f)];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(find.byKey(recapChapterKey(3)), findsNothing);
      expect(find.text(recapChapterTitles[2]), findsWidgets);
      expect(find.textContaining(recapChapterPart), findsOneWidget);
      // SUM-401 brings it; until then there is no dead button.
      expect(find.textContaining('aloud'), findsNothing);
      expect(recapWorld.asked, isEmpty, reason: 'nothing by itself');
    });

    testWidgets('says which chapters are missing, and where to look', (
      tester,
    ) async {
      recapWorld.isMatchUncertain = true;
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      expect(recapWords(tester, recapMessageKey), contains('is not sure'));
      expect(
        find.byKey(recapStepKey(RecapStep.chapterMatches)),
        findsOneWidget,
      );
    });
  });

  group('the story so far', () {
    testWidgets('is made from the chapters, and opens in the tab', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapWriteKey);
      // Three chapters, then the story.
      expect(recapWorld.asked, hasLength(4));
      expect(recapWorld.asked.map((a) => a.text).join(), isNot(contains('c4')));
      expect(find.textContaining(recapChapterWritten), findsNWidgets(3));
      await tapRecap(tester, recapReadAllKey);
      expect(find.byKey(recapListKey), findsNothing);
      expect(recapWords(tester, recapPageTitleKey), recapStoryTitle);
      expect(find.textContaining('make for a stockade'), findsOneWidget);
      expect(find.byKey(playerPlayPauseKey).hitTestable(), findsOneWidget);
      await tapRecap(tester, recapBackKey);
      expect(find.byKey(recapListKey), findsOneWidget);
      expect(recapWorld.asked, hasLength(4));
    });

    testWidgets('is made again only on request, and stays when that fails', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapWriteKey);
      await tapRecap(tester, recapReadAllKey);
      recapWorld.reply = (_) =>
          throw const AiServerException(AiServerFailure.timeout);
      await tapRecap(tester, recapAgainKey);
      expect(recapWorld.asked, hasLength(5));
      expect(recapWords(tester, recapMessageKey), contains('too long'));
      expect(find.textContaining('make for a stockade'), findsOneWidget);
      recapWorld.reply = (_) => 'Another story.';
      await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
      expect(recapWorld.asked, hasLength(6));
      expect(find.text('Another story.'), findsOneWidget);
      expect(find.byKey(recapMessageKey), findsNothing);
    });

    testWidgets('shows an answer as it is, without Markdown or links', (
      tester,
    ) async {
      const answer = '**Jim** goes [home](https://example.org).';
      recapWorld.reply = (_) => answer;
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapWriteKey);
      await tapRecap(tester, recapReadAllKey);
      expect(find.text(answer), findsOneWidget);
    });
  });

  group('a chapter', () {
    testWidgets('is made when it is opened, and once', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapChapterKey(1));
      expect(recapWords(tester, recapPageTitleKey), recapChapterTitles[1]);
      expect(find.text('What happens in c2p1.'), findsOneWidget);
      expect(
        recapWords(tester, recapLabelKey),
        contains(recapChapterTitles[1]),
      );
      await tapRecap(tester, recapBackKey);
      await tapRecap(tester, recapChapterKey(1));
      expect(recapWorld.asked, hasLength(1));
    });

    testWidgets('the Back of the system closes it, then the player', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapChapterKey(1));
      await tester.binding.handlePopRoute();
      await settleRecap(tester);
      expect(find.byKey(recapListKey), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('stays open while another tab shows, where Back closes the '
        'player', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapChapterKey(1));
      await tapRecap(tester, playerTabCoverKey);
      await openRecapTab(tester);
      expect(find.byKey(recapPageKey), findsOneWidget);
      await tapRecap(tester, playerTabCoverKey);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
    });
  });

  group('a name', () {
    testWidgets('is asked as a person or a place, and offered again', (
      tester,
    ) async {
      recapWorld.chapters[0][3] = 'c1p4 Here Ben Gunn came to the stockade.';
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapSomeoneMissingKey);
      expect(
        tester.widget<OutlinedButton>(find.byKey(recapPersonKey)).onPressed,
        isNull,
        reason: 'nothing typed',
      );
      await askRecapName(tester, '  Ben   Gunn ');
      expect(recapWords(tester, recapPageTitleKey), 'Ben Gunn');
      expect(find.byKey(recapTextKey), findsOneWidget);
      await tapRecap(tester, recapBackKey);
      await askRecapName(tester, 'stockade', recapPlaceKey);
      await tapRecap(tester, recapBackKey);
      expect(recapWorld.asked, hasLength(2));
      expect(recapWorld.asked[0].instruction, contains('Ben Gunn'));
      expect(
        recapWorld.asked[1].instruction,
        SummaryInstructions.place('stockade'),
      );
      final ben = recapNameChipKey(SummarySubject.character('Ben Gunn'));
      final place = recapNameChipKey(SummarySubject.place('stockade'));
      expect(tabLabel(tester, ben), 'Ben Gunn, person');
      expect(tabLabel(tester, place), 'stockade, place');
      await tapRecap(tester, ben);
      expect(recapWords(tester, recapPageTitleKey), 'Ben Gunn');
      expect(recapWorld.asked, hasLength(2));
    });

    testWidgets('that has not occurred is told, and nothing is sent', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await askRecapName(tester, 'Silver');
      expect(
        recapWords(tester, recapMessageKey),
        contains('"Silver" does not occur'),
      );
      expect(recapWorld.asked, isEmpty);
      await tapRecap(tester, recapBackKey);
      expect(
        find.byKey(recapNameChipKey(SummarySubject.character('Silver'))),
        findsNothing,
      );
    });
  });

  group('long work', () {
    testWidgets('tells how far it is, and stops on request', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      var answers = 0;
      final last = Completer<String>();
      recapWorld.reply = (_) => ++answers < 3 ? 'Chapter.' : last.future;
      await tapRecap(tester, recapWriteKey);
      expect(
        find.text('Summarising the chapters first: 3 of 3'),
        findsOneWidget,
      );
      expect(find.text(recapRunningHint), findsOneWidget);
      await tapRecap(tester, recapStopKey);
      expect(find.byKey(recapProgressKey), findsNothing);
      expect(recapWords(tester, recapMessageKey), startsWith('Stopped.'));
      last.complete('Too late.');
      await settleRecap(tester);
      expect(await stored(), hasLength(2), reason: 'finished ones are kept');
      // It goes on where it was.
      recapWorld.reply = (_) => 'Done.';
      await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
      expect(recapWorld.asked, hasLength(5));
      expect(find.text('Done.'), findsOneWidget);
    });

    testWidgets('goes on when the tab and the player are left', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      final answer = holdAnswers();
      await tapRecap(tester, recapChapterKey(1));
      expect(find.byKey(recapStopKey), findsOneWidget);
      await tapRecap(tester, playerTabCoverKey);
      await tapRecap(tester, playerCloseKey);
      expect(find.byType(FullScreenPlayer), findsNothing);
      await tapRecap(tester, miniPlayerOpenKey);
      expect(find.byKey(playerCoverKey), findsOneWidget);
      await openRecapTab(tester);
      expect(find.textContaining(recapChapterRunning), findsOneWidget);
      await tapRecap(tester, recapChapterKey(1));
      expect(find.byKey(recapStopKey), findsOneWidget, reason: 'the same one');
      await tapRecap(tester, playerCloseKey);
      answer.complete('What happened.');
      await settleRecap(tester);
      expect(await stored(), [SummarySubject.chapter(1)]);
      await tapRecap(tester, miniPlayerOpenKey);
      await tapRecap(tester, recapChapterKey(1));
      expect(find.text('What happened.'), findsOneWidget);
      expect(recapWorld.asked, hasLength(1));
    });

    testWidgets('that failed while the player was closed says so later', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      final answer = holdAnswers();
      await tapRecap(tester, recapWriteKey);
      await tapRecap(tester, playerCloseKey);
      answer.completeError(
        const AiServerException(AiServerFailure.cannotConnect),
      );
      await settleRecap(tester);
      await tapRecap(tester, miniPlayerOpenKey);
      expect(
        recapWords(tester, recapMessageKey),
        contains('could not be reached'),
      );
    });

    testWidgets('is stopped when the text is removed', (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      final answer = holdAnswers();
      await tapRecap(tester, recapWriteKey);
      await tapRecap(tester, playerCloseKey);
      await recapWorld.removeText();
      await settleRecap(tester);
      answer.complete('Too late.');
      await settleRecap(tester);
      expect(recapWorld.asked, hasLength(1));
      expect(await stored(), isEmpty);
    });
  });

  group('the model comes from the settings of this moment:', () {
    for (final (name, change) in [
      (
        'consent withdrawn',
        (AiServerController c) => c.withdrawConsent(firstAiSourceId),
      ),
      ('server removed', (AiServerController c) => c.remove(firstAiSourceId)),
      (
        'another model',
        (AiServerController c) => c.chooseModel(firstAiSourceId, 'qwen3.5'),
      ),
      ('another source', (AiServerController c) => c.use('other')),
    ]) {
      testWidgets('$name ends the running request and sends no other', (
        tester,
      ) async {
        // Never answered: only the model of the settings can end it.
        holdAnswers();
        await openRecapPlayer(tester);
        await addRecapSource(tester, 'other');
        await openRecapTab(tester);
        await tapRecap(tester, recapWriteKey);
        expect(find.byKey(recapStopKey), findsOneWidget);
        final settings = ProviderScope.containerOf(
          tester.element(find.byType(FullScreenPlayer)),
        );
        unawaited(change(settings.read(aiServerProvider.notifier)));
        await settleRecap(tester);
        expect(find.byKey(recapStopKey), findsNothing);
        expect(recapWorld.asked, hasLength(1));
        expect(await stored(), isEmpty);
      });
    }

    testWidgets('the next summary is made by the model chosen since', (
      tester,
    ) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapChapterKey(1));
      expect(recapWords(tester, recapLabelKey), contains('gemma4'));
      await tapRecap(tester, recapBackKey);
      unawaited(
        ProviderScope.containerOf(tester.element(find.byType(FullScreenPlayer)))
            .read(aiServerProvider.notifier)
            .chooseModel(firstAiSourceId, 'qwen3.5'),
      );
      await settleRecap(tester);
      await tapRecap(tester, recapChapterKey(0));
      expect(recapWords(tester, recapLabelKey), contains('qwen3.5'));
    });
  });

  for (final error in <Object>[
    const LibraryException(LibraryErrorKind.notFound, 'the text of the book'),
    StateError('the text of the book'),
  ]) {
    testWidgets('${error.runtimeType} while the tab opens is told, and can be '
        'tried again', (tester) async {
      recapWorld.unreadable = error;
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(recapWords(tester, recapMessageKey), recapUnreadable);
      expect(find.textContaining('the text of the book'), findsNothing);
      recapWorld.unreadable = null;
      await tester.tap(find.text(RecapStep.tryAgain.label));
      await settleRecap(tester);
      expect(find.byKey(recapListKey), findsOneWidget);
    });
  }

  testWidgets('a look that fails keeps what was read, and says so', (
    tester,
  ) async {
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(recapUnreadableKey), findsNothing);
    recapWorld.unreadable = StateError('the text of the book');
    await tapRecap(tester, playerTabCoverKey);
    await openRecapTab(tester);
    expect(find.byKey(recapReadAllKey), findsOneWidget);
    expect(find.text(recapUnreadable), findsOneWidget);
    await tapRecap(tester, recapReadAllKey);
    expect(find.text(recapUnreadable), findsOneWidget);
    expect(find.byKey(recapTextKey), findsOneWidget);
    recapWorld.unreadable = null;
    await tester.tap(find.text(RecapStep.tryAgain.label));
    await settleRecap(tester);
    expect(find.text(recapUnreadable), findsNothing);
    expect(find.byKey(recapTextKey), findsOneWidget);
  });

  testWidgets('the keyboard learns nothing from the names', (tester) async {
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapSomeoneMissingKey);
    final field = tester.widget<TextField>(
      find.byKey(recapNameKey, skipOffstage: false),
    );
    expect(field.enableIMEPersonalizedLearning, isFalse);
  });

  group('a question that is needed after the tab was left', () {
    for (final (name, consent, leave) in [
      ('consent, on Cover', false, playerTabCoverKey),
      ('consent, player closed', false, playerCloseKey),
      ('home network, on Cover', true, playerTabCoverKey),
    ]) {
      testWidgets('is not shown, and the user can ask again: $name', (
        tester,
      ) async {
        recapWorld.network
          ..now = LocalNetworkStatus.notAllowed
          ..afterRequest = LocalNetworkStatus.allowed;
        await openRecapPlayer(tester, consent: consent);
        await openRecapTab(tester);
        final sheet = consent ? aiLocalNetworkSheetKey : aiConsentSheetKey;
        // The question comes only when these are known.
        final hold = Completer<void>();
        recapWorld.hold = hold;
        recapWorld.network.hold = hold;
        await tapRecap(tester, recapWriteKey);
        expect(find.byKey(recapStopKey), findsOneWidget);
        await tapRecap(tester, leave);
        hold.complete();
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          expect(find.byKey(sheet), findsNothing);
        }
        expect(recapWorld.asked, isEmpty);
        if (leave == playerCloseKey) await ensurePlayerOpen(tester);
        await settleRecap(tester);
        if (find.byKey(recapListKey).evaluate().isEmpty) {
          await openRecapTab(tester);
        }
        expect(
          recapWords(tester, recapMessageKey),
          contains('Nothing was sent'),
        );
        await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
        expect(find.byKey(sheet), findsOneWidget);
      });
    }
  });

  group('the home network', () {
    testWidgets('is asked for after the consent and before a request', (
      tester,
    ) async {
      recapWorld.network
        ..now = LocalNetworkStatus.notAllowed
        ..afterRequest = LocalNetworkStatus.allowed;
      await openRecapPlayer(tester, consent: false);
      await openRecapTab(tester);
      await tapRecap(tester, recapWriteKey);
      expect(find.byKey(aiConsentSheetKey), findsOneWidget);
      expect(find.byKey(aiLocalNetworkSheetKey), findsNothing);
      await tapRecap(tester, aiConsentYesKey);
      expect(find.byKey(aiLocalNetworkSheetKey), findsOneWidget);
      await tapRecap(tester, aiLocalNetworkNotNowKey);
      expect(recapWorld.asked, isEmpty);
      expect(recapWords(tester, recapMessageKey), contains('Nothing was sent'));
      // The consent is there now: only the network is asked for.
      await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
      expect(find.byKey(aiConsentSheetKey), findsNothing);
      await tapRecap(tester, aiLocalNetworkGoKey);
      expect(recapWorld.network.requests, 1);
      expect(recapWorld.asked, isNotEmpty);
    });

    testWidgets('a refusal leads to the settings of the system', (
      tester,
    ) async {
      recapWorld.network
        ..now = LocalNetworkStatus.notAllowed
        ..afterRequest = LocalNetworkStatus.notAllowed;
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapWriteKey);
      await tapRecap(tester, aiLocalNetworkGoKey);
      expect(recapWorld.asked, isEmpty);
      expect(recapWords(tester, recapMessageKey), contains('not allowed'));
      expect(
        find.byKey(recapStepKey(RecapStep.systemSettings)),
        findsOneWidget,
      );
    });
  });

  for (final (what, status, words) in [
    ('the request', 400, ['Anthropic refused', 'Use a key for one workspace']),
    ('to write about the text', null, ['Anthropic declined', 'another model']),
  ]) {
    testWidgets('Anthropic refuses $what: the tab says so and what to do', (
      tester,
    ) async {
      recapWorld.reply = (_) =>
          throw AiServerException(AiServerFailure.refused, statusCode: status);
      await openRecapPlayer(tester, address: AiCompany.anthropic.baseAddress);
      await openRecapTab(tester);
      await tapRecap(tester, recapChapterKey(1));
      final message = recapWords(tester, recapMessageKey);
      for (final part in words) {
        expect(message, contains(part));
      }
      expect(find.byKey(recapTextKey), findsNothing);
      await tapRecap(tester, recapStepKey(RecapStep.aiSettings));
      await tester.pumpAndSettle();
      expect(find.byType(AiServerScreen), findsOneWidget);
    });
  }

  testWidgets('the way to the settings, and the player opens again after it', (
    tester,
  ) async {
    recapWorld.readTokens = 10;
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapChapterKey(1));
    expect(recapWords(tester, recapMessageKey), contains('did not read'));
    expect(find.byKey(recapTextKey), findsNothing);
    await tapRecap(tester, recapStepKey(RecapStep.aiSettings));
    await tester.pumpAndSettle();
    expect(find.byType(AiServerScreen), findsOneWidget);
    expect(find.byType(FullScreenPlayer), findsNothing);
    await tapRecap(tester, miniPlayerOpenKey);
    expect(find.byType(FullScreenPlayer), findsOneWidget);
    expect(find.byKey(recapListKey), findsOneWidget);
  });

  testWidgets('after Reset progress no summary is left to see', (tester) async {
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, playerCloseKey);
    await testLibrary.progress.resetProgress(recapWorld.bookId);
    await recapWorld.play(0.5);
    await tapRecap(tester, miniPlayerOpenKey);
    expect(find.byKey(recapListKey), findsOneWidget);
    expect(find.byKey(recapLabelKey), findsNothing);
    expect(find.textContaining(recapChapterWritten), findsNothing);
    expect(await recapWorld.store.read(recapWorld.bookId, _story), isNotNull);
  });

  testWidgets('playback goes on untouched', (tester) async {
    await openRecapPlayer(tester);
    final calls = List.of(testPlayer.backend.calls);
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, recapReadAllKey);
    // A drag scrolls the summary and does not close the player.
    await tester.fling(find.byKey(recapTextKey), const Offset(0, 300), 2000);
    await settleRecap(tester);
    expect(find.byType(FullScreenPlayer), findsOneWidget);
    expect(testPlayer.backend.calls, calls);
  });
}
