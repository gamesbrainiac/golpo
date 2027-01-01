// "Prepare while charging" in the running app (add-book-summaries task 4.2):
// what starts the work, what keeps it from starting, that it never asks the
// user anything, and that what the user asks for goes first. The rules of the
// work itself are tested in golpo_core.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ahead_harness.dart';
import '../../../support/ai_server_harness.dart' show homeAddress;
import '../../../support/player_ui_harness.dart';
import '../../../support/recap_harness.dart';

void main() {
  late FakeQuietWork device;

  Future<RecapWorld> open(
    WidgetTester tester, {
    double heard = 2.5,
    bool consent = true,
    String address = secureHomeAddress,
  }) => openAheadPlayer(
    tester,
    device = FakeQuietWork(),
    heard: heard,
    consent: consent,
    address: address,
  );

  const turn = turnAhead;
  const tick = passAheadInterval;

  Future<List<int>> stored() async => [
    for (final s in await recapWorld.store.all(recapWorld.bookId))
      ?s.subject.textChapter,
  ]..sort();

  void expectNoQuestion() {
    expect(find.byKey(aiConsentSheetKey), findsNothing);
    expect(find.byKey(aiLocalNetworkSheetKey), findsNothing);
  }

  testWidgets('is off by default', (tester) async {
    final world = await open(tester);
    await tick(tester);
    expect(device.asked, 0);
    expect(world.asked, isEmpty);
  });

  testWidgets('makes the finished chapters, and the tab shows them', (
    tester,
  ) async {
    final world = await open(tester);
    await openRecapTab(tester);
    await turn(tester, on: true);
    expect(await stored(), [0, 1]);
    expect(world.asked, hasLength(2));
    expectNoQuestion();
    // The open tab knows of it: the chapter opens with its summary.
    await tapRecap(tester, recapChapterKey(1));
    expect(
      find.descendant(
        of: find.byKey(recapTextKey),
        matching: find.textContaining('What happens in c2p1.'),
      ),
      findsOneWidget,
    );
    expect(world.asked, hasLength(2));
    // The next one, once it was heard to the end.
    await world.play(3);
    await tick(tester);
    expect(await stored(), [0, 1, 2]);
  });

  testWidgets('waits for the charger and the network', (tester) async {
    await open(tester);
    device.met = false;
    await turn(tester, on: true);
    await tick(tester);
    expect(recapWorld.asked, isEmpty);
    device.met = true;
    await tick(tester);
    expect(await stored(), [0, 1]);
  });

  testWidgets('without a consent it asks nobody anything', (tester) async {
    final world = await open(tester, consent: false);
    await turn(tester, on: true);
    await tick(tester);
    expect(world.asked, isEmpty);
    expectNoQuestion();
    // It begins when the user has agreed.
    await appContainer(tester)
        .read(aiServerProvider.notifier)
        .giveConsent(firstAiSourceId, AiServerAddress.parse(secureHomeAddress));
    await settleRecap(tester);
    expect(await stored(), [0, 1]);
  });

  testWidgets('never brings up the question of iOS', (tester) async {
    recapWorld.network.now = LocalNetworkStatus.askedOnConnect;
    final world = await open(tester);
    await turn(tester, on: true);
    await tick(tester);
    expect(world.asked, isEmpty);
    expect(world.network.probed, isEmpty);
    expectNoQuestion();
    // The user asks for a chapter, and the server is reached.
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    await settleRecap(tester);
    final byTheUser = world.asked.length;
    expect(byTheUser, greaterThan(0));
    await world.play(4);
    await tick(tester);
    expect(await stored(), containsAll([0, 1, 3]));
    expect(
      await SecureAiServerStore(world.secure, firstAiSourceId).readReached(),
      AiServerReached.home,
    );
  });

  testWidgets('never brings up the question of Android', (tester) async {
    recapWorld.network.now = LocalNetworkStatus.notAllowed;
    final world = await open(tester);
    await turn(tester, on: true);
    await tick(tester);
    expect(world.asked, isEmpty);
    expect(world.network.requests, 0);
    expectNoQuestion();
  });

  testWidgets('what the user asks for goes first', (tester) async {
    final world = await open(tester, heard: 3);
    final never = Completer<String>();
    world.reply = (request) =>
        request.text.startsWith('c1p1 ') ? never.future : 'For the user.';
    await turn(tester, on: true);
    expect(world.asked, hasLength(1));
    final subject = SummarySubject.chapter(2);
    unawaited(
      appContainer(tester)
          .read(recapJobsProvider.notifier)
          .ask(
            tester.element(find.byType(Scaffold).first),
            world.bookId,
            subject,
            isShown: () => true,
          ),
    );
    await settleRecap(tester);
    expect(world.asked[1].text, startsWith('c3p1 '));
    expect(await stored(), [2]);
    // Afterwards it goes on where it was.
    expect(world.asked[2].text, startsWith('c1p1 '));
  });

  testWidgets('waits while the people and places are looked for that the user '
      'asked for', (tester) async {
    giveRecapNames();
    final world = await open(tester);
    final names = world.replyNames;
    final held = Completer<void>();
    world.replyNames = (request) async {
      await held.future;
      return names(request);
    };
    await openRecapTab(tester);
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(recapNamesStopKey), findsOneWidget);
    final byTheUser = world.asked.length;
    // There is a finished chapter without a summary now.
    await world.play(4);
    await turn(tester, on: true);
    await tick(tester);
    expect(world.asked, hasLength(byTheUser));
    expect(world.askedNames, hasLength(1));
    held.complete();
    await settleRecap(tester);
    await settleRecap(tester);
    expect(find.byKey(recapNamesProgressKey), findsNothing);
    expect(await stored(), contains(3));
  });

  testWidgets('ends with the text of the book, and with the server', (
    tester,
  ) async {
    final world = await open(tester);
    final never = Completer<String>();
    world.reply = (_) => never.future;
    await turn(tester, on: true);
    expect(world.asked, hasLength(1));
    await world.removeText();
    await settleRecap(tester);
    never.complete('Too late.');
    await tick(tester);
    expect(await stored(), isEmpty);
    expect(world.asked, hasLength(1));
  });

  testWidgets('switched off, only the running request is finished', (
    tester,
  ) async {
    final world = await open(tester);
    final answer = Completer<String>();
    world.reply = (_) => answer.future;
    await turn(tester, on: true);
    await turn(tester, on: false);
    answer.complete('The first chapter.');
    await settleRecap(tester);
    await tick(tester);
    expect(world.asked, hasLength(1));
    expect(await stored(), [0]);
  });

  testWidgets('a server that is off is not asked at every look', (
    tester,
  ) async {
    final world = await open(tester);
    world.reply = (_) =>
        throw const AiServerException(AiServerFailure.cannotConnect);
    await turn(tester, on: true);
    for (var i = 0; i < 12; i++) {
      await tick(tester);
    }
    // At once, after 15 and after 45 minutes.
    expect(world.asked, hasLength(3));
    expect(find.textContaining('could not be reached'), findsNothing);
  });

  testWidgets('another source is used only with its own switch', (
    tester,
  ) async {
    final world = await open(tester);
    await addRecapSource(tester, 'other');
    final controller = appContainer(tester).read(aiServerProvider.notifier);
    final answer = Completer<String>();
    world.reply = (_) => answer.future;
    await turn(tester, on: true);
    expect(world.sentTo, hasLength(1));
    unawaited(controller.use('other'));
    await settleRecap(tester);
    answer.complete('Too late.');
    await tick(tester);
    await tick(tester);
    // The rest of the work does not go to it.
    expect(world.sentTo, hasLength(1));
    expect(await stored(), isEmpty);
    world.reply = (_) => 'A summary.';
    await turn(tester, on: true);
    expect(await stored(), [0, 1]);
    expect(world.sentTo.skip(1).map((sent) => sent.origin).toSet(), {
      'https://192.168.1.77:11434',
    });
  });

  testWidgets('sends nothing over plain http, also at home', (tester) async {
    final world = await open(tester, address: homeAddress);
    await turn(tester, on: true);
    await tick(tester);
    expect(world.asked, isEmpty);
  });

  group('leaving the app', () {
    Future<void> go(WidgetTester tester, List<AppLifecycleState> way) async {
      way.forEach(tester.binding.handleAppLifecycleStateChanged);
      await settleRecap(tester);
    }

    Future<void> leave(WidgetTester tester) => go(tester, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);

    Future<void> comeBack(WidgetTester tester) => go(tester, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    const lost = AiServerException(AiServerFailure.cannotConnect);

    for (final failsAway in [true, false]) {
      testWidgets('a request lost by it is no failure; it is told '
          '${failsAway ? 'before' : 'after'} the return', (tester) async {
        final world = await open(tester);
        final answer = Completer<String>();
        world.reply = (_) =>
            world.asked.length == 1 ? answer.future : 'A summary.';
        await turn(tester, on: true);
        expect(world.asked, hasLength(1));
        await leave(tester);
        if (failsAway) {
          answer.completeError(lost);
          await settleRecap(tester);
        }
        await comeBack(tester);
        if (!failsAway) {
          answer.completeError(lost);
          await settleRecap(tester);
        }
        // The clock stands still: no pause is waited for.
        expect(await stored(), [0, 1]);
      });
    }

    testWidgets('a server that is off is still not asked at every look', (
      tester,
    ) async {
      final world = await open(tester);
      world.reply = (_) => throw lost;
      await leave(tester);
      await turn(tester, on: true);
      for (var i = 0; i < 12; i++) {
        await tick(tester);
      }
      expect(world.asked, hasLength(3));
      // Each return is worth one more request.
      await comeBack(tester);
      expect(world.asked, hasLength(4));
      await tick(tester);
      expect(world.asked, hasLength(4));
    });
  });
}
