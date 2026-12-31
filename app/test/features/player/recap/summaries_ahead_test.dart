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
import 'package:golpo/features/player/recap/summaries_ahead_starter.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_setting.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo/platform/quiet_work/quiet_work_conditions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/player_harness.dart';
import '../../../support/player_ui_harness.dart';
import '../../../support/recap_harness.dart';
import '../../../support/shell_harness.dart';

final class _Device implements QuietWorkConditions {
  bool met = true;
  int asked = 0;

  @override
  Future<bool> areMet() async {
    asked++;
    return met;
  }
}

void main() {
  late _Device device;

  Future<RecapWorld> open(
    WidgetTester tester, {
    double heard = 2.5,
    bool consent = true,
  }) async {
    device = _Device();
    recapWorld.moreOverrides.add(
      quietWorkConditionsProvider.overrideWithValue(device),
    );
    wrapAppForThisTest((app) => SummariesAheadStarter(child: app));
    return openRecapPlayer(tester, heard: heard, consent: consent);
  }

  Future<void> turn(WidgetTester tester, {required bool on}) async {
    final store = await appContainer(tester).read(aiAheadStoreProvider.future);
    await store.setBool(summariesAheadSettingKey, on);
    await settleRecap(tester);
  }

  Future<void> tick(WidgetTester tester) async {
    testPlayer.clock.advance(summariesAheadInterval);
    await settleRecap(tester);
  }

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
        .giveConsent(AiServerAddress.parse('http://192.168.1.20:11434/v1'));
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
      await SecureAiServerStore(world.secure).readReached(),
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
}
