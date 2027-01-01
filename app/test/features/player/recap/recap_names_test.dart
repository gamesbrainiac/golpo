// The people and places in the Recap tab (add-book-summaries task 7.3, design
// D20): nobody has to type a name, the story never waits for them, and nothing
// that goes wrong with them hides it.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../../support/player_text_harness.dart' show tabLabel;
import '../../../support/player_ui_harness.dart';
import '../../../support/recap_harness.dart';

void main() {
  Finder row(int i) => find.byKey(recapHeardNameKey(i), skipOffstage: false);

  /// The labels of the rows, in order.
  List<String> rows(WidgetTester tester) => [
    for (var i = 0; row(i).evaluate().isNotEmpty; i++)
      tabLabel(tester, recapHeardNameKey(i))!,
  ];

  Future<void> open(WidgetTester tester, {bool consent = true}) async {
    giveRecapNames();
    await openRecapPlayer(tester, consent: consent);
    await openRecapTab(tester);
  }

  /// As an older Golpo left it: a story, its chapters and no names.
  Future<void> openWithOldStory(WidgetTester tester) async {
    await open(tester);
    final names = recapWorld.replyNames;
    final never = Completer<String>();
    recapWorld.replyNames = (_) => never.future;
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, recapNamesStopKey);
    recapWorld
      ..replyNames = names
      ..askedNames.clear()
      ..asked.clear();
  }

  testWidgets('are listed after the story, without typing or another tap', (
    tester,
  ) async {
    await open(tester);
    expect(find.text(recapNamesNone), findsOneWidget);
    expect(find.byKey(recapNameKey), findsNothing);
    expect(find.byKey(recapFindNamesKey), findsNothing);
    expect(recapWorld.askedNames, isEmpty, reason: 'nothing by itself');
    await tapRecap(tester, recapWriteKey);
    // Three chapters, and once more to join them.
    expect(recapWorld.askedNames, hasLength(4));
    expect(find.text(recapNamesNone), findsNothing);
    expect(
      tabLabel(tester, recapHeardNameKey(0)),
      'Jim Hawkins, person, the boy who tells the story',
    );
    expect(rows(tester), hasLength(5));
    await tapRecap(tester, recapAllNamesKey);
    final all = rows(tester);
    expect(all, hasLength(9));
    final places = all.indexWhere((l) => l.contains(', place, '));
    expect(all.skip(places), everyElement(contains(', place, ')));
    expect(all[places], startsWith('Admiral Benbow'), reason: '3 chapters');
    expect(find.text(recapFewerNames), findsOneWidget);
    await tapRecap(tester, recapAllNamesKey);
    expect(rows(tester), hasLength(5));
    expect(
      recapWords(tester, recapNamesLabelKey),
      allOf(contains('AI (gemma4'), contains('can be wrong')),
    );
    expect(
      recapWords(tester, recapNamesLabelKey),
      contains(recapChapterTitles[2]),
    );
  });

  testWidgets('a tap opens the summary of one', (tester) async {
    await open(tester);
    await tapRecap(tester, recapWriteKey);
    recapWorld.asked.clear();
    await tapRecap(tester, recapHeardNameKey(0));
    expect(recapWords(tester, recapPageTitleKey), 'Jim Hawkins');
    expect(
      recapWorld.asked.single.instruction,
      SummaryInstructions.character('Jim Hawkins'),
    );
    for (final key in [
      recapTextKey,
      recapLabelKey,
      recapReadAloudKey,
      recapAgainKey,
    ]) {
      expect(find.byKey(key), findsOneWidget, reason: '$key');
    }
    await tapRecap(tester, recapBackKey);
    // Not once more beside the list.
    expect(
      find.byKey(recapNameChipKey(SummarySubject.character('Jim Hawkins'))),
      findsNothing,
    );
  });

  testWidgets('two people of one name are two rows, told apart by their line, '
      'with one summary', (tester) async {
    HeardName jim(String line, int chapter) => HeardName(
      kind: SummaryKind.character,
      names: const ['Jim Hawkins'],
      line: line,
      textChapters: [chapter],
    );
    recapWorld.moreOverrides.add(
      recapProvider.overrideWith((ref, bookId) async {
        final service = await ref.watch(summaryServiceProvider.future);
        final ready = await service.recap(bookId) as RecapReady;
        return RecapView(
          state: RecapReady(
            chapters: ready.chapters,
            leftOut: ready.leftOut,
            summaries: ready.summaries,
            earlier: ready.earlier,
            names: BookNames(
              entries: [jim('the boy', 0), jim('his grandfather', 1)],
              missing: const [],
              isJoined: true,
              reaches: SummaryPlace.endOf(ready.chapters.last),
              model: 'gemma4',
            ),
          ),
          titles: const RecapTitles(audio: recapChapterTitles),
          hasText: true,
        );
      }),
    );
    await open(tester);
    expect(tester.takeException(), isNull);
    const both = [
      'Jim Hawkins, person, the boy',
      'Jim Hawkins, person, his grandfather',
    ];
    expect(rows(tester), both);
    await tapRecap(tester, recapHeardNameKey(1));
    expect(find.byKey(recapTextKey), findsOneWidget);
    await tapRecap(tester, recapBackKey);
    expect(rows(tester), both);
    expect(
      find.byKey(recapNameChipKey(SummarySubject.character('Jim Hawkins'))),
      findsNothing,
    );
    // Golpo looks for the name, so the answer is about both.
    await tapRecap(tester, recapHeardNameKey(0));
    expect(find.byKey(recapTextKey), findsOneWidget);
    expect(recapWorld.asked, hasLength(1));
  });

  testWidgets('a summary under another of its names is found again', (
    tester,
  ) async {
    await open(tester);
    await askRecapName(tester, 'Hawkins');
    await tapRecap(tester, recapBackKey);
    recapWorld.replyNames = (request) =>
        request.instruction == NameInstructions.join
        ? ''
        : 'PERSON | Jim Hawkins; Hawkins | the boy who tells the story';
    await tapRecap(tester, recapWriteKey);
    recapWorld.asked.clear();
    final chip = recapNameChipKey(SummarySubject.character('Hawkins'));
    expect(find.byKey(chip), findsNothing);
    await tapRecap(tester, recapHeardNameKey(0));
    expect(recapWords(tester, recapPageTitleKey), 'Jim Hawkins');
    expect(find.byKey(recapTextKey), findsOneWidget);
    expect(recapWorld.asked, isEmpty);
  });

  testWidgets('"Someone missing?" opens the field, and what was asked and is '
      'not in the list stays', (tester) async {
    await open(tester);
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, recapSomeoneMissingKey);
    expect(find.byKey(recapNameKey), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tapRecap(tester, recapSomeoneMissingKey);
    expect(find.byKey(recapNameKey), findsNothing);
    await askRecapName(tester, 'word');
    expect(find.byKey(recapTextKey), findsOneWidget);
    await tapRecap(tester, recapBackKey);
    expect(find.byKey(recapNameKey), findsNothing, reason: 'closed again');
    final chip = recapNameChipKey(SummarySubject.character('word'));
    expect(tabLabel(tester, chip), 'word, person');
    recapWorld.asked.clear();
    await tapRecap(tester, chip);
    expect(recapWords(tester, recapPageTitleKey), 'word');
    expect(recapWorld.asked, isEmpty);
  });

  testWidgets('the story is there while they are looked for, one chapter after '
      'the other, until the user stops it', (tester) async {
    await open(tester);
    final names = recapWorld.replyNames;
    final second = Completer<String>();
    recapWorld.replyNames = (request) =>
        recapWorld.askedNames.length < 2 ? names(request) : second.future;
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(recapReadAllKey), findsOneWidget);
    expect(find.byKey(recapProgressKey), findsNothing);
    expect(
      find.text('Looking for people and places: chapter 2 of 3'),
      findsOneWidget,
    );
    expect(rows(tester), isNotEmpty, reason: 'those of the first chapter');
    await tapRecap(tester, recapNamesStopKey);
    expect(find.byKey(recapNamesProgressKey), findsNothing);
    expect(
      find.text('Stopped. The names that were found are kept.'),
      findsOneWidget,
    );
    expect(rows(tester), isNotEmpty);
    expect(find.byKey(recapReadAllKey), findsOneWidget);
    recapWorld.replyNames = names;
    await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
    expect(find.byKey(recapNamesMessageKey), findsNothing);
    expect(rows(tester), hasLength(5));
  });

  testWidgets('a summary the user asks for goes first, and they go on by '
      'themselves', (tester) async {
    await open(tester);
    final names = recapWorld.replyNames;
    var isHeld = true;
    recapWorld.replyNames = (request) =>
        isHeld ? Completer<String>().future : names(request);
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(recapNamesStopKey), findsOneWidget);
    final answer = Completer<String>();
    recapWorld.reply = (_) => answer.future;
    await askRecapName(tester, 'word');
    expect(recapWorld.askedNames, hasLength(1));
    await tapRecap(tester, recapBackKey);
    expect(find.text(recapNamesWaiting), findsOneWidget);
    expect(find.byKey(recapNamesMessageKey), findsNothing);
    isHeld = false;
    answer.complete('About a word.');
    await settleRecap(tester);
    expect(find.byKey(recapNamesMessageKey), findsNothing);
    expect(find.byKey(recapNamesProgressKey), findsNothing);
    expect(rows(tester), hasLength(5));
  });

  testWidgets('a story made while they are looked for is followed by those of '
      'what was heard since', (tester) async {
    await open(tester);
    final names = recapWorld.replyNames;
    var isHeld = true;
    recapWorld.replyNames = (request) =>
        isHeld ? Completer<String>().future : names(request);
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, playerTabCoverKey);
    await recapWorld.play(4.5);
    await openRecapTab(tester);
    isHeld = false;
    await tapRecap(tester, recapUpdateKey);
    await settleRecap(tester);
    await settleRecap(tester);
    expect(
      recapWorld.askedNames.any((a) => a.text.startsWith('c5p1 ')),
      isTrue,
    );
    expect(find.byKey(recapFindNamesKey), findsNothing);
    expect(
      recapWords(tester, recapNamesLabelKey),
      contains(recapChapterTitles[4]),
    );
  });

  testWidgets('a story that is stopped is followed by no look for names', (
    tester,
  ) async {
    await open(tester);
    recapWorld.reply = (_) => Completer<String>().future;
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, recapStopKey);
    expect(recapWorld.askedNames, isEmpty);
  });

  testWidgets('a failure is told under the list and leaves the story', (
    tester,
  ) async {
    await open(tester);
    recapWorld.replyNames = (_) =>
        throw const AiServerException(AiServerFailure.cannotConnect);
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(recapReadAllKey), findsOneWidget);
    expect(
      recapWords(tester, recapMessageKey),
      allOf(contains('people and places'), contains('could not be reached')),
    );
    expect(find.byKey(recapFindNamesKey), findsNothing, reason: 'try again');
  });

  testWidgets('a story of before gets them on request, and is not made again', (
    tester,
  ) async {
    await openWithOldStory(tester);
    // The player is new, and with it the tab: nothing is sent for opening it.
    appContainer(tester).invalidate(recapJobsProvider);
    await settleRecap(tester);
    expect(recapWorld.askedNames, isEmpty);
    expect(find.text(recapNamesMissing), findsOneWidget);
    expect(find.text(recapFindNames), findsOneWidget);
    await tapRecap(tester, recapFindNamesKey);
    expect(rows(tester), hasLength(5));
    expect(recapWorld.asked, isEmpty);
    expect(find.byKey(recapFindNamesKey), findsNothing);
  });

  testWidgets('of what was heard since come with the next update', (
    tester,
  ) async {
    await open(tester);
    await tapRecap(tester, recapWriteKey);
    await tapRecap(tester, playerTabCoverKey);
    await recapWorld.play(4.5);
    await openRecapTab(tester);
    expect(find.byKey(recapFindNamesKey), findsNothing);
    expect(rows(tester), hasLength(5), reason: 'what was found stays');
    recapWorld.askedNames.clear();
    await tapRecap(tester, recapUpdateKey);
    await settleRecap(tester);
    // The rest of chapter 3, chapters 4 and 5, and the joining.
    expect(recapWorld.askedNames, hasLength(4));
  });

  testWidgets('a book without names says so', (tester) async {
    await openRecapPlayer(tester);
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    expect(find.text(recapNamesEmpty), findsOneWidget);
    expect(find.byKey(recapNamesLabelKey), findsNothing);
    expect(find.byKey(recapSomeoneMissingKey), findsOneWidget);
  });

  testWidgets('looking for them asks for the consent first', (tester) async {
    await open(tester);
    await tapRecap(tester, recapChapterKey(0));
    await tapRecap(tester, recapBackKey);
    await appContainer(tester)
        .read(aiServerProvider.notifier)
        .withdrawConsent(firstAiSourceId);
    await settleRecap(tester);
    await tapRecap(tester, recapFindNamesKey);
    expect(find.byKey(aiConsentSheetKey), findsOneWidget);
    await tapRecap(tester, aiConsentNoKey);
    expect(recapWorld.askedNames, isEmpty);
    expect(recapWords(tester, recapMessageKey), contains('Nothing was sent'));
    await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
    await tapRecap(tester, aiConsentYesKey);
    expect(rows(tester), isNotEmpty);
  });
}
