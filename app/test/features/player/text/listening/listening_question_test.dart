// Golpo's question before it listens (locate-by-listening task 6.12, design
// D9g): what the scenarios of `golpo-asks-once-before-it-listens-screen` and
// `when-golpo-does-not-ask-screen` leave out.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/listening_tab_harness.dart';
import '../../../../support/paragraph_actions_harness.dart' show driven;
import '../../../../support/real_font_harness.dart';

void main() {
  setUpAll(useRealFonts);

  ListeningSwitchState switchNow() =>
      listeningTab.follow.container.read(listeningSwitchProvider).requireValue;

  testWidgets('while it waits the switch counts as off and the position button '
      'is there; the answer yes takes it away', (tester) async {
    final tab = await openListeningTab(tester, on: null);
    expect(tab.message(tester), listeningOffer);
    expect(await tab.choice(tester), ListeningChoice.off);
    expect(find.byKey(followIndicatorKey), findsOneWidget);
    await tab.tap(tester, listeningOfferYesKey);
    expect(await tab.choice(tester), ListeningChoice.on);
    expect(find.byKey(followIndicatorKey), findsNothing);
  });

  testWidgets('no switch in Settings, as before Android 13: no question', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: null, offered: false);
    expect(tab.seen, isEmpty);
    expect(await tab.choice(tester), ListeningChoice.unasked);
  });

  for (final support in [
    SpeechSupport.permissionRefused,
    SpeechSupport.deviceUnsupported,
    SpeechSupport.microphoneRisk,
  ]) {
    testWidgets('${support.name}: no question', (tester) async {
      final tab = await openListeningTab(tester, on: null, support: support);
      expect(tab.seen, isEmpty);
      expect(await tab.choice(tester), ListeningChoice.unasked);
    });
  }

  testWidgets('a text without words to search: no question', (tester) async {
    final tab = await openListeningTab(tester, on: null, searchable: false);
    expect(tab.seen, isEmpty);
    expect(await tab.choice(tester), ListeningChoice.unasked);
  });

  testWidgets('not while the app is away, or a dialog of the system is open', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: null, shown: false);
    void app(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    app(AppLifecycleState.inactive);
    tab.follow.shownNotifier.value = true;
    await tab.settle(tester);
    expect(tab.message(tester), isNull);
    app(AppLifecycleState.hidden);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(await tab.choiceNow(tester), ListeningChoice.unasked);
    app(AppLifecycleState.inactive);
    app(AppLifecycleState.resumed);
    await tab.settle(tester);
    expect(tab.message(tester), listeningOffer);
  });

  testWidgets('stays after a look at the cover, while the player is open', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: null);
    tab.follow.shownNotifier.value = false;
    await tab.settle(tester);
    tab.follow.shownNotifier.value = true;
    await tab.settle(tester);
    expect(tab.message(tester), listeningOffer);
    expect(tab.follow.rig.said.where((s) => s == listeningOffer), hasLength(1));
  });

  testWidgets('turned on in Settings while it waits: the question goes', (
    tester,
  ) async {
    final tab = await openListeningTab(tester, on: null);
    tab.setOn(true);
    await tab.settle(tester);
    expect(find.byKey(listeningQuestionKey), findsNothing);
    expect(await tab.heard(tester, 1), hasLength(1));
  });

  testWidgets('iPhone: missing language data is asked about in the same step', (
    tester,
  ) async {
    final tab = await openListeningTab(
      tester,
      on: null,
      support: SpeechSupport.needsDownload,
    );
    await tab.tap(tester, listeningOfferYesKey);
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    expect(tab.recogniser.prepared, isEmpty);
    expect(await tab.choice(tester), ListeningChoice.off);
    await tab.tap(tester, languageDataYesKey);
    expect(tab.recogniser.prepared, ['en']);
    expect(await tab.choice(tester), ListeningChoice.on);
    expect(await tab.heard(tester, 1), hasLength(1));
  });

  testWidgets('no to the language data: off, and never again', (tester) async {
    final tab = await openListeningTab(
      tester,
      on: null,
      support: SpeechSupport.needsDownload,
    );
    await tab.tap(tester, listeningOfferYesKey);
    await tab.tap(tester, languageDataNoKey);
    expect(tab.message(tester), listeningStaysOff);
    expect(tab.recogniser.prepared, isEmpty);
    await expectOffAndNeverAskedAgain(tester);
  });

  testWidgets('language data that does not come: on, and the question to try '
      'again; no counts for that language only', (tester) async {
    final tab = await openListeningTab(
      tester,
      on: null,
      support: SpeechSupport.needsDownload,
    );
    tab.recogniser.supportAfterPrepare = SpeechSupport.needsDownload;
    await tab.tap(tester, listeningOfferYesKey);
    await tab.tap(tester, languageDataYesKey);
    expect(await tab.choice(tester), ListeningChoice.on);
    await tab.letMessageGo(tester);
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    await tab.tap(tester, languageDataNoKey);
    expect(
      tab.message(tester),
      listeningLanguageDeclined(SearchStrings.languageName('en') ?? 'en'),
    );
    expect(await tab.choice(tester), ListeningChoice.on);
    expect(
      await driven(
        tester,
        () =>
            ListeningSetting(DriftSettingsStore(tab.follow.db!))
                .declinedLanguages(),
      ),
      {'en'},
    );
    await tab.letMessageGo(tester);
    await tab.reopen(tester);
    await tab.pause(tester);
    expect(find.byKey(listeningQuestionKey), findsNothing);
    expect(find.byKey(languageDataYesKey), findsNothing);
    expect(await tab.choice(tester), ListeningChoice.on);
  });

  testWidgets('the data of a further language, left without an answer: not '
      'again while the app runs, and the switch stays on', (tester) async {
    final tab = await openListeningTab(
      tester,
      support: SpeechSupport.needsDownload,
    );
    expect(tab.message(tester), listeningDownloadQuestion('English'));
    await tab.reopen(tester);
    await tab.pause(tester);
    expect(find.byKey(listeningQuestionKey), findsNothing);
    expect(await tab.choice(tester), ListeningChoice.on);
  });

  group('Android', () {
    Future<ListeningTabRig> explained(WidgetTester tester) async {
      final tab = await openListeningTab(
        tester,
        on: null,
        android: true,
        support: SpeechSupport.needsPermission,
      );
      await tab.tap(tester, listeningOfferYesKey);
      expect(tab.message(tester), listeningExplanation);
      return tab;
    }

    testWidgets('no to the explanation: off, and Android asked nothing', (
      tester,
    ) async {
      final tab = await explained(tester);
      await tab.tap(tester, listeningOfferNoKey);
      expect(tab.message(tester), listeningStaysOff);
      expect(tab.recogniser.prepared, isEmpty);
      await expectOffAndNeverAskedAgain(tester);
    });

    testWidgets("Android's question closed without an answer: off", (
      tester,
    ) async {
      final tab = await explained(tester);
      tab.recogniser.supportAfterPrepare = SpeechSupport.needsPermission;
      await tab.tap(tester, listeningOfferYesKey);
      expect(tab.message(tester), listeningStaysOff);
      await expectOffAndNeverAskedAgain(tester);
      expect(tab.recogniser.prepared, hasLength(1));
    });

    testWidgets('the player closed at the explanation: off, and Settings can '
        'turn it on', (tester) async {
      final tab = await explained(tester);
      await tab.reopen(tester);
      expect(switchNow().step, ListeningStep.idle);
      expect(switchNow().canChange, isTrue);
      expect(tab.recogniser.prepared, isEmpty);
      await expectOffAndNeverAskedAgain(tester);
    });
  });

  testWidgets('by keyboard: both answers are reached, and the focus is not '
      'lost with the question', (tester) async {
    final tab = await openListeningTab(tester, on: null);
    bool focused(Key key) => Focus.of(
      tester.element(
        find.descendant(of: find.byKey(key), matching: find.byType(Text)),
      ),
    ).hasPrimaryFocus;
    Future<void> tabTo(Key key) async {
      for (var i = 0; i < 30 && !focused(key); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(focused(key), isTrue);
    }

    await tabTo(listeningOfferYesKey);
    await tabTo(listeningOfferNoKey);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tab.settle(tester);
    expect(find.byKey(listeningQuestionKey), findsNothing);
    expect(tab.contentsHasFocus(tester), isTrue);
  });

  for (final dark in [true, false]) {
    final name = dark ? 'dark' : 'light';
    for (final (state, width, scale) in [
      ('question', 390.0, 1.0),
      ('explanation', 390.0, 1.0),
      ('question_text_200', 320.0, 2.0),
      ('explanation_text_200', 320.0, 2.0),
    ]) {
      testWidgets('golden: $state, $name', (tester) async {
        final explanation = state.startsWith('explanation');
        final tab = await openListeningTab(
          tester,
          on: null,
          dark: dark,
          size: Size(width, 640),
          textScale: scale,
          android: explanation,
          support: explanation
              ? SpeechSupport.needsPermission
              : SpeechSupport.ready,
        );
        if (explanation) await tab.tap(tester, listeningOfferYesKey);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/listening_${state}_$name.png'),
        );
      }, tags: ['golden']);
    }
  }
}
