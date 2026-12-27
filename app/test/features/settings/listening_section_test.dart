@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/listening_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

void main() {
  setUpAll(useRealFonts);

  testWidgets('is off after installation and stored as off', (tester) async {
    await openListeningSettings(tester);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
    // Asking the device what it can do reads nothing and asks nothing.
    expect(testRecogniser.prepared, isEmpty);
    expect(testRecogniser.requests, isEmpty);
    expect(find.byKey(listeningStatusKey), findsNothing);
  });

  testWidgets('has no switch where the platform is not an iPhone', (
    tester,
  ) async {
    await ensureGolpoApp(tester);
    await tester.tap(navDestination('Settings'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('About'),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    expect(find.byKey(listeningSwitchKey), findsNothing);
    expect(find.text(listeningTitle), findsNothing);
  });

  testWidgets('ready: on at once, kept across a restart, off again', (
    tester,
  ) async {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(testRecogniser.prepared, isEmpty);
    await restartGolpoApp(tester);
    await openListeningSettings(tester);
    expect(listeningSwitchIsOn(tester), isTrue);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
  });

  testWidgets('turning it off cancels a running recognition', (tester) async {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    testRecogniser.answer = null;
    final running = testRecogniser.recognise(
      SpeechWindowRequest.before(
        const Duration(minutes: 1),
        location: 'x',
        language: 'en',
      ),
    );
    expect(testRecogniser.isRunning, isTrue);
    await tapListeningSwitch(tester);
    expect(await running, isA<SpeechWindowCancelled>());
  });

  testWidgets('needs a download: asks first, then loads, then is on', (
    tester,
  ) async {
    testRecogniser.supportNow = SpeechSupport.needsDownload;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    expect(listeningStatusText(tester), listeningDownloadQuestion('English'));
    expect(testRecogniser.prepared, isEmpty);
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pumpAndSettle();
    expect(testRecogniser.prepared, ['en-US']);
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(find.byKey(listeningStatusKey), findsNothing);
  });

  testWidgets('shows progress while the language data loads', (tester) async {
    testRecogniser.supportNow = SpeechSupport.needsDownload;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    final gate = prepareGate = Completer<void>();
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pump();
    expect(find.byKey(listeningProgressKey), findsOneWidget);
    expect(listeningStatusText(tester), listeningLoading);
    expect(find.byKey(listeningDownloadYesKey), findsNothing);
    // Nothing can be changed while it loads.
    await tester.tap(find.byKey(listeningSwitchKey));
    await tester.pump();
    expect(listeningSwitchIsOn(tester), isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(listeningProgressKey), findsNothing);
    expect(listeningSwitchIsOn(tester), isTrue);
  });

  testWidgets('cancelling the question leaves it off, with a way to retry', (
    tester,
  ) async {
    testRecogniser.supportNow = SpeechSupport.needsDownload;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    await tester.tap(find.byKey(listeningDownloadNoKey));
    await tester.pumpAndSettle();
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(listeningStatusText(tester), listeningDownloadMissing('English'));
    expect(testRecogniser.prepared, isEmpty);
    // Trying again asks the question again.
    await tester.tap(find.byKey(listeningTryAgainKey));
    await tester.pumpAndSettle();
    expect(listeningStatusText(tester), listeningDownloadQuestion('English'));
  });

  testWidgets('a download that fails offline leaves it off and retryable', (
    tester,
  ) async {
    testRecogniser
      ..supportNow = SpeechSupport.needsDownload
      ..supportAfterPrepare = SpeechSupport.needsDownload;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pumpAndSettle();
    expect(testRecogniser.prepared, ['en-US']);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
    expect(listeningStatusText(tester), listeningDownloadMissing('English'));
    // Back online: the same way works.
    testRecogniser.supportAfterPrepare = SpeechSupport.ready;
    await tester.tap(find.byKey(listeningTryAgainKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pumpAndSettle();
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(find.byKey(listeningStatusKey), findsNothing);
  });

  testWidgets('data that changes nothing: a note, on, no second question', (
    tester,
  ) async {
    testRecogniser
      ..supportNow = SpeechSupport.needsDownload
      ..supportAfterPrepare = SpeechSupport.languageUnsupported;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pumpAndSettle();
    expect(testRecogniser.prepared, ['en-US']);
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(
      listeningStatusText(tester),
      listeningLanguageUnsupported('English'),
    );
    expect(find.byKey(listeningDownloadYesKey), findsNothing);
    expect(find.byKey(listeningTryAgainKey), findsNothing);
  });

  testWidgets('permission is asked only after the switch is turned on', (
    tester,
  ) async {
    testRecogniser
      ..supportNow = SpeechSupport.needsPermission
      ..supportAfterPrepare = SpeechSupport.ready;
    await openListeningSettings(tester);
    expect(testRecogniser.prepared, isEmpty);
    await tapListeningSwitch(tester);
    expect(testRecogniser.prepared, ['en-US']);
    expect(listeningSwitchIsOn(tester), isTrue);
  });

  testWidgets('permission refused: off, says so, opens the system settings', (
    tester,
  ) async {
    testRecogniser
      ..supportNow = SpeechSupport.needsPermission
      ..supportAfterPrepare = SpeechSupport.permissionRefused;
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(listeningStatusText(tester), listeningPermissionRefused);
    await tester.tap(find.byKey(listeningOpenSettingsKey));
    await tester.pumpAndSettle();
    expect(listeningSettingsOpened, 1);
    // The listener allowed it there and comes back.
    testRecogniser.supportNow = SpeechSupport.ready;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(listeningStatusKey), findsNothing);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isTrue);
  });

  testWidgets('deviceUnsupported: cannot be turned on, says why', (
    tester,
  ) async {
    testRecogniser.supportNow = SpeechSupport.deviceUnsupported;
    await openListeningSettings(tester);
    expect(listeningStatusText(tester), listeningDeviceUnsupported);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(testRecogniser.prepared, isEmpty);
    expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
  });

  group('languages', () {
    testWidgets(
      'a device language without recognition does not stop an English text',
      (tester) async {
        // The device runs in a language it cannot recognise (here en-US stands
        // for it); the linked text is English and ready.
        supportByLanguage['en-US'] = SpeechSupport.languageUnsupported;
        testRecogniser.supportNow = SpeechSupport.ready;
        await linkTextInLanguage('en-GB');
        await openListeningSettings(tester);
        await tapListeningSwitch(tester);
        expect(listeningSwitchIsOn(tester), isTrue);
        expect(find.byKey(listeningStatusKey), findsNothing);
        expect(testRecogniser.prepared, isEmpty);
      },
    );

    testWidgets('no linked text: the device language is asked about', (
      tester,
    ) async {
      supportByLanguage['en-US'] = SpeechSupport.needsDownload;
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      expect(listeningStatusText(tester), listeningDownloadQuestion('English'));
      await tester.tap(find.byKey(listeningDownloadYesKey));
      await tester.pumpAndSettle();
      expect(testRecogniser.prepared, ['en-US']);
      expect(testRecogniser.lastLanguagesInUse, {'en-US'});
    });

    testWidgets('no linked text, language unknown to the device: a note, on', (
      tester,
    ) async {
      testRecogniser.supportNow = SpeechSupport.languageUnsupported;
      await openListeningSettings(tester);
      expect(
        listeningStatusText(tester),
        listeningLanguageUnsupported('English'),
      );
      expect(listeningSwitchIsOn(tester), isFalse);
      await tapListeningSwitch(tester);
      expect(listeningSwitchIsOn(tester), isTrue);
      expect(appContainer(tester).read(listeningEnabledProvider), isTrue);
      expect(
        listeningStatusText(tester),
        listeningLanguageUnsupported('English'),
      );
      expect(testRecogniser.prepared, isEmpty);
    });

    testWidgets('two texts, one ready and one missing: on, no question', (
      tester,
    ) async {
      supportByLanguage['nl'] = SpeechSupport.needsDownload;
      supportByLanguage['en'] = SpeechSupport.ready;
      await linkTextInLanguage('nl');
      await linkTextInLanguage('en');
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      expect(listeningSwitchIsOn(tester), isTrue);
      expect(find.byKey(listeningDownloadYesKey), findsNothing);
      expect(testRecogniser.prepared, isEmpty);
    });

    testWidgets('two texts, both need something: asks about the missing one', (
      tester,
    ) async {
      supportByLanguage['fr'] = SpeechSupport.languageUnsupported;
      supportByLanguage['nl'] = SpeechSupport.needsDownload;
      await linkTextInLanguage('fr');
      await linkTextInLanguage('nl');
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      expect(listeningStatusText(tester), listeningDownloadQuestion('Dutch'));
      await tester.tap(find.byKey(listeningDownloadYesKey));
      await tester.pumpAndSettle();
      expect(testRecogniser.prepared, ['nl']);
      expect(testRecogniser.lastLanguagesInUse, {'fr', 'nl'});
      expect(listeningSwitchIsOn(tester), isTrue);
    });
  });

  testWidgets('a permission lost later shows, and the switch stays on', (
    tester,
  ) async {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    testRecogniser
      ..supportNow = SpeechSupport.needsPermission
      ..supportAfterPrepare = SpeechSupport.ready;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(appContainer(tester).read(listeningEnabledProvider), isTrue);
    expect(listeningStatusText(tester), listeningPermissionLost);
    await tester.tap(find.byKey(listeningAllowKey));
    await tester.pumpAndSettle();
    expect(find.byKey(listeningStatusKey), findsNothing);
    expect(listeningSwitchIsOn(tester), isTrue);
  });

  testWidgets('language data lost later shows, and the switch stays on', (
    tester,
  ) async {
    await openListeningSettings(tester);
    await tapListeningSwitch(tester);
    testRecogniser.supportNow = SpeechSupport.needsDownload;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(listeningStatusText(tester), listeningDownloadMissing('English'));
    await tester.tap(find.byKey(listeningTryAgainKey));
    await tester.pumpAndSettle();
    expect(listeningStatusText(tester), listeningDownloadQuestion('English'));
    await tester.tap(find.byKey(listeningDownloadYesKey));
    await tester.pumpAndSettle();
    expect(find.byKey(listeningStatusKey), findsNothing);
    expect(listeningSwitchIsOn(tester), isTrue);
  });

  group('accessibility', () {
    testWidgets('the screen reader hears label, state and the sentence', (
      tester,
    ) async {
      ensureScreenReader(tester);
      await openListeningSettings(tester);
      final node = nodeOf(tester, listeningSwitchKey);
      expect(spokenText(node), 'Find the place by listening, off');
      expect(node.getSemanticsData().hint, listeningSentence);
      expect(
        tester.getSize(find.byKey(listeningSwitchKey)).height,
        greaterThanOrEqualTo(48),
      );
      await tapListeningSwitch(tester);
      expect(spokenText(nodeOf(tester, listeningSwitchKey)), endsWith(', on'));
      releaseScreenReader();
    });

    testWidgets('a problem is the hint of the switch and a live region', (
      tester,
    ) async {
      ensureScreenReader(tester);
      testRecogniser.supportNow = SpeechSupport.deviceUnsupported;
      await openListeningSettings(tester);
      expect(
        nodeOf(tester, listeningSwitchKey).getSemanticsData().hint,
        listeningDeviceUnsupported,
      );
      final status = tester.getSemantics(
        find.bySemanticsLabel(listeningDeviceUnsupported).last,
      );
      expect(status.getSemanticsData().label, listeningDeviceUnsupported);
      expect(status.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      releaseScreenReader();
    });

    testWidgets('the keyboard turns it on and its buttons answer', (
      tester,
    ) async {
      testRecogniser.supportNow = SpeechSupport.needsDownload;
      await openListeningSettings(tester);
      Future<void> focus(Finder target) async {
        for (var i = 0; i < 80; i++) {
          final context = FocusManager.instance.primaryFocus?.context;
          if (context != null &&
              find
                  .descendant(of: target, matching: find.byType(Focus))
                  .evaluate()
                  .any((e) => e == context)) {
            return;
          }
          if (context != null &&
              context.findAncestorWidgetOfExactType<Focus>() != null &&
              target.evaluate().any((e) => _isAncestor(e, context))) {
            return;
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        fail('the keyboard never reached $target');
      }

      await focus(find.byKey(listeningSwitchKey));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(listeningDownloadYesKey), findsOneWidget);
      await focus(find.byKey(listeningDownloadYesKey));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(listeningSwitchIsOn(tester), isTrue);
    });

    for (final support in [
      null,
      SpeechSupport.needsDownload,
      SpeechSupport.permissionRefused,
      SpeechSupport.languageUnsupported,
      SpeechSupport.deviceUnsupported,
    ]) {
      testWidgets('fits 320 points at 200% text: ${support?.name ?? 'ready'}', (
        tester,
      ) async {
        useDevice(tester, phone, size: const Size(320, 640), textScale: 2);
        if (support != null) testRecogniser.supportNow = support;
        await openListeningSettings(tester);
        if (support == SpeechSupport.needsDownload) {
          await tapListeningSwitch(tester);
        }
        expect(tester.takeException(), isNull);
        for (final key in [
          listeningSwitchKey,
          listeningDownloadYesKey,
          listeningDownloadNoKey,
          listeningOpenSettingsKey,
        ]) {
          final finder = find.byKey(key);
          if (finder.evaluate().isEmpty) continue;
          await tester.ensureVisible(finder);
          final rect = tester.getRect(finder);
          expect(rect.height, greaterThanOrEqualTo(44), reason: '$key');
          expect(rect.right, lessThanOrEqualTo(320), reason: '$key');
        }
        if (find.byKey(listeningStatusKey).evaluate().isNotEmpty) {
          await tester.ensureVisible(find.byKey(listeningStatusKey));
          expect(
            tester.getRect(find.byKey(listeningStatusKey)).right,
            lessThanOrEqualTo(320),
          );
        }
      });
    }
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final state in ['off', 'question', 'refused']) {
      testWidgets(
        'Listening section ${brightness.name}, $state, 320 points at 200%',
        tags: ['golden'],
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          // Tall, so that the whole section is in the picture.
          useDevice(tester, phone, size: const Size(320, 1300), textScale: 2);
          switch (state) {
            case 'question':
              testRecogniser.supportNow = SpeechSupport.needsDownload;
            case 'refused':
              testRecogniser
                ..supportNow = SpeechSupport.needsPermission
                ..supportAfterPrepare = SpeechSupport.permissionRefused;
          }
          await openListeningSettings(tester);
          if (state != 'off') await tapListeningSwitch(tester);
          await Scrollable.ensureVisible(
            tester.element(find.byType(ListeningSection)),
            alignment: 0,
          );
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(Scaffold).first,
            matchesGoldenFile(
              'goldens/listening_${state}_${brightness.name}.png',
            ),
          );
        },
      );
    }
  }
}

bool _isAncestor(Element ancestor, BuildContext context) {
  var found = false;
  context.visitAncestorElements((element) {
    if (identical(element, ancestor)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}
