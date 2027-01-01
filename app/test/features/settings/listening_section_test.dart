@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/listening_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/settings_section.dart';
import '../../support/shell_harness.dart';

void main() {
  setUpAll(useRealFonts);

  testWidgets('is on after installation, and nothing listens before the '
      'question', (tester) async {
    await openListeningSettings(tester, asInstalled: true);
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(listeningStatusText(tester), listeningAsksOnce);
    expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
    // Asking the device what it can do reads nothing and asks nothing.
    expect(testRecogniser.prepared, isEmpty);
    expect(testRecogniser.requests, isEmpty);
  });

  testWidgets('turned off before Golpo has asked: off, kept, and on again', (
    tester,
  ) async {
    await openListeningSettings(tester, asInstalled: true);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isFalse);
    expect(find.byKey(listeningStatusKey), findsNothing);
    final setting = ListeningSetting(DriftSettingsStore(testLibrary.db));
    expect(await setting.choice(), ListeningChoice.off);
    await restartGolpoApp(tester);
    await openListeningSettings(tester, asInstalled: true);
    expect(listeningSwitchIsOn(tester), isFalse);
    await tapListeningSwitch(tester);
    expect(listeningSwitchIsOn(tester), isTrue);
    expect(await setting.choice(), ListeningChoice.on);
  });

  for (final (support, words) in [
    (SpeechSupport.deviceUnsupported, listeningDeviceUnsupported),
    (SpeechSupport.permissionRefused, listeningPermissionRefused),
  ]) {
    testWidgets('after installation, ${support.name}: off, and says why', (
      tester,
    ) async {
      testRecogniser.supportNow = support;
      await openListeningSettings(tester, asInstalled: true);
      expect(listeningSwitchIsOn(tester), isFalse);
      expect(listeningStatusText(tester), words);
      await tapListeningSwitch(tester);
      expect(listeningSwitchIsOn(tester), isFalse);
      expect(testRecogniser.prepared, isEmpty);
    });
  }

  for (final support in [
    SpeechSupport.needsPermission,
    SpeechSupport.needsDownload,
  ]) {
    testWidgets('after installation, ${support.name}: nothing is wrong yet', (
      tester,
    ) async {
      testRecogniser.supportNow = support;
      await openListeningSettings(tester, asInstalled: true);
      expect(listeningSwitchIsOn(tester), isTrue);
      expect(listeningStatusText(tester), listeningAsksOnce);
    });
  }

  testWidgets('has no switch where the device is not offered one', (
    tester,
  ) async {
    await ensureGolpoApp(tester);
    await openSettingsOverview(tester);
    expect(settingsRow(SettingsSection.about), findsOneWidget);
    expect(settingsRow(SettingsSection.listening), findsNothing);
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

  group('Android', () {
    setUp(showListeningSwitchOfAndroid);

    testWidgets('the sentence names the permission and what could happen', (
      tester,
    ) async {
      await openListeningSettings(tester);
      expect(find.text(listeningSentenceAndroid), findsOneWidget);
      expect(find.text(listeningSentence), findsNothing);
      for (final part in [
        'microphone permission',
        'up to 3 seconds',
        'records and stores nothing',
      ]) {
        expect(listeningSentenceAndroid, contains(part));
        expect(
          listeningExplanation,
          contains(part.replaceAll('microphone permission', 'permission')),
        );
      }
      for (final text in [
        listeningSentenceAndroid,
        listeningExplanation,
        listeningMicrophoneRisk,
        listeningPermissionRefusedAndroid,
        listeningPermissionLostAndroid,
        listeningDeviceUnsupportedAndroid,
        listeningDownloadQuestionAndroid('English'),
        listeningDownloadMissingAndroid('English'),
      ]) {
        expect(text, isNot(matches('iPhone|iOS|Apple')));
      }
    });

    testWidgets('a refusal is said once and never asked again', (tester) async {
      testRecogniser
        ..supportNow = SpeechSupport.needsPermission
        ..supportAfterPrepare = SpeechSupport.permissionRefused;
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      await tester.tap(find.byKey(listeningExplanationYesKey));
      await tester.pumpAndSettle();
      expect(listeningSwitchIsOn(tester), isFalse);
      expect(listeningStatusText(tester), listeningPermissionRefusedAndroid);
      expect(find.byKey(listeningOpenSettingsKey), findsOneWidget);
      await tapListeningSwitch(tester);
      expect(find.byKey(listeningExplanationYesKey), findsNothing);
      expect(testRecogniser.microphoneAllowed, 1);
    });

    testWidgets('after the permission the language data has its own question', (
      tester,
    ) async {
      testRecogniser
        ..supportNow = SpeechSupport.needsPermission
        ..supportAfterPrepare = SpeechSupport.needsDownload;
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      await tester.tap(find.byKey(listeningExplanationYesKey));
      await tester.pumpAndSettle();
      expect(testRecogniser.prepared, hasLength(1));
      expect(
        listeningStatusText(tester),
        listeningDownloadQuestionAndroid('English'),
      );
      testRecogniser.supportAfterPrepare = SpeechSupport.ready;
      await tester.tap(find.byKey(listeningDownloadYesKey));
      await tester.pumpAndSettle();
      expect(testRecogniser.prepared, hasLength(2));
      expect(testRecogniser.microphoneAllowed, 1);
      expect(listeningSwitchIsOn(tester), isTrue);
    });

    testWidgets('a permission that ended is explained again before it is '
        'asked for', (tester) async {
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      testRecogniser.supportNow = SpeechSupport.needsPermission;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(listeningStatusText(tester), listeningPermissionLostAndroid);
      expect(testRecogniser.prepared, isEmpty);
      await tester.tap(find.byKey(listeningAllowKey));
      await tester.pumpAndSettle();
      expect(listeningStatusText(tester), listeningExplanation);
      expect(testRecogniser.prepared, isEmpty);
      await tester.tap(find.byKey(listeningExplanationYesKey));
      await tester.pumpAndSettle();
      expect(testRecogniser.microphoneAllowed, 1);
      expect(find.byKey(listeningStatusKey), findsNothing);
    });

    testWidgets('a device marked by a safeguard: off, for good, and why', (
      tester,
    ) async {
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      expect(appContainer(tester).read(listeningEnabledProvider), isTrue);
      testRecogniser.supportNow = SpeechSupport.microphoneRisk;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
      expect(listeningStatusText(tester), listeningMicrophoneRisk);
      await tapListeningSwitch(tester);
      expect(listeningSwitchIsOn(tester), isFalse);
      expect(testRecogniser.prepared, isEmpty);
    });

    testWidgets('the screen reader hears the explanation', (tester) async {
      ensureScreenReader(tester);
      testRecogniser.supportNow = SpeechSupport.needsPermission;
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      final status = tester.getSemantics(
        find.bySemanticsLabel(listeningExplanation).last,
      );
      expect(status.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      releaseScreenReader();
    });

    testWidgets('the explanation fits 320 points at 200% text', (tester) async {
      useDevice(tester, phone, size: const Size(320, 640), textScale: 2);
      testRecogniser.supportNow = SpeechSupport.needsPermission;
      await openListeningSettings(tester);
      await tapListeningSwitch(tester);
      expect(tester.takeException(), isNull);
      for (final key in [
        listeningExplanationYesKey,
        listeningExplanationNoKey,
      ]) {
        await tester.ensureVisible(find.byKey(key));
        final rect = tester.getRect(find.byKey(key));
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.right, lessThanOrEqualTo(320));
      }
    });
  });

  test(
    'Android is asked whether there is a switch; an iPhone is not',
    () async {
      Future<bool> shown(
        WatchedFolderPlatform platform, {
        bool? offered,
      }) async {
        final container = ProviderContainer(
          overrides: [
            watchedFolderPlatformProvider.overrideWithValue(platform),
            listeningOfferedProvider.overrideWith(
              (ref) async => offered ?? fail('nobody asks here'),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(listeningSwitchShownProvider, (_, _) {});
        if (offered != null) {
          await container.read(listeningOfferedProvider.future);
        }
        return container.read(listeningSwitchShownProvider);
      }

      expect(await shown(WatchedFolderPlatform.ios), isTrue);
      expect(await shown(WatchedFolderPlatform.other), isFalse);
      expect(await shown(WatchedFolderPlatform.android, offered: true), isTrue);
      expect(
        await shown(WatchedFolderPlatform.android, offered: false),
        isFalse,
      );
    },
  );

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
    for (final state in ['installed', 'off', 'question', 'refused']) {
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
          await openListeningSettings(
            tester,
            asInstalled: state == 'installed',
          );
          if (state == 'question' || state == 'refused') {
            await tapListeningSwitch(tester);
          }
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
