// The overview of Settings (settings-overview design D1 to D4 and D6). What
// the feature files say is not repeated here.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_summaries_visibility.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/overview/settings_state.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../../support/ai_server_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/library_harness.dart';
import '../../support/listening_harness.dart';
import '../../support/notification_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/settings_overview_harness.dart';
import '../../support/settings_section.dart';
import '../../support/unlinked_texts_harness.dart';
import '../../support/watched_folder_harness.dart';
import '../../theme/font_loader.dart';

const _https = 'https://ai.example/v1';

void main() {
  setUpAll(loadGolpoFonts);

  String? line(WidgetTester tester, SettingsSection section) =>
      settingsStateLine(tester, section);

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  group('the lines', () {
    testWidgets('of a new installation', (tester) async {
      await openFullOverview(tester);
      expect(
        {for (final s in settingsRowsShown()) s: line(tester, s)},
        {
          SettingsSection.appearance: 'Theme: System',
          SettingsSection.playback: 'Speed, skip buttons, sleep timer',
          SettingsSection.notifications: '4 of 4 on',
          SettingsSection.listening: 'On',
          SettingsSection.aiSummaries: 'Not set up',
          SettingsSection.unlinkedTexts: 'None',
          SettingsSection.downloads: 'Over Wi-Fi only',
          SettingsSection.watchedFolder: 'No folder chosen',
          SettingsSection.plugins: 'None installed',
          SettingsSection.backup: 'Export or import your library',
          SettingsSection.searchHistory: 'On this device only',
          SettingsSection.acquisitionHistory: 'What plugins got for you',
          SettingsSection.about: 'Version 1.2.3',
        },
      );
    });

    testWidgets('follow what is there, and no address is shown', (
      tester,
    ) async {
      pluginScenario
        ..plugin('Mock Store')
        ..plugin('Clock');
      seedWatchedTree();
      final world = await openFullOverview(
        tester,
        watched: true,
        aiAddress: homeAddress,
      );
      unlinkedScenario.port.setTexts([draculaText]);
      await tester.pumpAndSettle();
      expect(line(tester, SettingsSection.plugins), '2 installed');
      expect(line(tester, SettingsSection.unlinkedTexts), '1 text');
      expect(line(tester, SettingsSection.watchedFolder), 'Audiobooks');
      expect(
        line(tester, SettingsSection.aiSummaries),
        'Your own server, gemma4:12b',
      );
      final host = AiServerAddress.parse(homeAddress).host;
      expect(find.textContaining(host), findsNothing);
      expect(find.textContaining(secretToken), findsNothing);
      // The overview asked for nothing and connected to nothing.
      expect(world.asked, 0);
      expect(world.network.requests, 0);
      expect(testNotifier.requests, 0);
      expect(testRecogniser.prepared, isEmpty);
    });

    testWidgets('notifications: how many are on, and when none can come', (
      tester,
    ) async {
      await openFullOverview(tester);
      await openSettingsSection(tester, SettingsSection.notifications);
      await tester.tap(find.byKey(sleepTimerNotificationsSwitchKey));
      await tester.pumpAndSettle();
      await openSettingsOverview(tester);
      expect(line(tester, SettingsSection.notifications), '3 of 4 on');

      // Refused in the system settings, and the listener comes back.
      await (await appContainer(tester)
              .read(playbackSettingsStoreProvider.future))
          .setNotificationPermissionAsked();
      testNotifier.current = NotificationPermissionStatus.denied;
      await comeBack(tester);
      expect(
        line(tester, SettingsSection.notifications),
        'Off in the system settings',
      );
      testNotifier.current = NotificationPermissionStatus.granted;
      await comeBack(tester);
      expect(line(tester, SettingsSection.notifications), '3 of 4 on');
      expect(testNotifier.requests, 0);
    });

    for (final (support, words) in [
      (SpeechSupport.deviceUnsupported, 'Not possible on this device'),
      (SpeechSupport.needsPermission, 'Golpo does not have the permission'),
      (SpeechSupport.needsDownload, 'The language data is missing'),
      (SpeechSupport.languageUnsupported, 'On'),
    ]) {
      testWidgets('finding your place, switched on, ${support.name}', (
        tester,
      ) async {
        testRecogniser.supportNow = support;
        await testLibrary.ready;
        await ListeningSetting(DriftSettingsStore(testLibrary.db))
            .setOn(on: true);
        await openFullOverview(tester);
        expect(line(tester, SettingsSection.listening), words);
        expect(testRecogniser.prepared, isEmpty);
      });
    }

    testWidgets('finding your place, off: nothing is missing', (tester) async {
      testRecogniser.supportNow = SpeechSupport.permissionRefused;
      await testLibrary.ready;
      await ListeningSetting(DriftSettingsStore(testLibrary.db))
          .setOn(on: false);
      await openFullOverview(tester);
      expect(line(tester, SettingsSection.listening), 'Off');
    });
  });

  group('the name of an AI source', () {
    AiSource source(String name, [String? address = homeAddress]) => AiSource(
      id: 'a',
      name: name,
      address: address == null ? null : AiServerAddress.parse(address),
    );
    final host = AiServerAddress.parse(homeAddress).host;
    for (final (what, given, expected) in [
      ('made up for a server', source(host), 'Your own server'),
      ('made up for a second one', source('$host (2)'), 'Your own server'),
      ('an address in it', source('http://elsewhere/v1'), 'Your own server'),
      ('of the listener', source('Attic'), 'Attic'),
      (
        'made up on the internet',
        source('ai.example', _https),
        'Your own server',
      ),
      ('without its address', source(host, null), 'AI source'),
    ]) {
      test(what, () => expect(aiSourceNameWithoutAddress(given), expected));
    }
  });

  group('the rows', () {
    testWidgets('a section that is not there has none, nor an empty group', (
      tester,
    ) async {
      await openFullOverview(
        tester,
        platform: WatchedFolderPlatform.other,
        hasListening: false,
        overrides: [aiSummariesShownProvider.overrideWithValue(false)],
      );
      expect(
        settingsRowsShown(),
        SettingsSection.values.toSet().difference({
          SettingsSection.aiSummaries,
          SettingsSection.listening,
          SettingsSection.watchedFolder,
        }),
      );
      expect(find.text('Text and summaries'), findsOneWidget);
    });

    testWidgets('are at least 56 high and open their own pages', (
      tester,
    ) async {
      await openFullOverview(tester);
      for (final section in SettingsSection.values) {
        expect(
          tester.getSize(settingsRow(section)).height,
          greaterThanOrEqualTo(56),
        );
        await openSettingsSection(tester, section);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
      }
    });

    testWidgets('a link straight to a page leads back to the overview', (
      tester,
    ) async {
      await openFullOverview(tester);
      for (final section in SettingsSection.values) {
        GoRouter.of(tester.element(find.byType(SettingsScreen)))
            .go(section.location);
        await tester.pumpAndSettle();
        expect(settingsPage(section), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
      }
      GoRouter.of(tester.element(find.byType(SettingsScreen)))
          .go(listeningAttemptsLocation);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(listeningAttemptsBackKey));
      await tester.pumpAndSettle();
      expect(settingsPage(SettingsSection.listening), findsOneWidget);
    });
  });

  testWidgets('the device is asked about speech once for list and page', (
    tester,
  ) async {
    await openFullOverview(tester);
    expect(supportAsked, 1);
    await openSettingsSection(tester, SettingsSection.listening);
    expect(supportAsked, 1);
    await comeBack(tester);
    expect(supportAsked, 2);
  });

  group('goldens', () {
    for (final dark in [false, true]) {
      final name = dark ? 'dark' : 'light';
      Future<void> open(
        WidgetTester tester,
        Size size, {
        double textScale = 1,
        bool problems = false,
      }) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        useDevice(tester, phone, size: size, textScale: textScale);
        pluginScenario
          ..plugin('Mock Store')
          ..plugin('Clock');
        seedWatchedTree();
        if (problems) {
          importRigDocuments().revoke(watchedTree);
          testRecogniser.supportNow = SpeechSupport.needsPermission;
          await testLibrary.ready;
          await ListeningSetting(DriftSettingsStore(testLibrary.db))
              .setOn(on: true);
        }
        await openFullOverview(tester, watched: true, aiAddress: homeAddress);
        expectOverviewReadable(tester);
      }

      testWidgets('phone, $name', tags: ['golden'], (tester) async {
        await open(tester, const Size(390, 1180));
        await expectLater(
          find.byType(Scaffold).first,
          matchesGoldenFile('goldens/settings_overview_phone_$name.png'),
        );
      });

      testWidgets('problems, $name', tags: ['golden'], (tester) async {
        await open(tester, const Size(390, 844), problems: true);
        await expectLater(
          find.byType(Scaffold).first,
          matchesGoldenFile('goldens/settings_overview_problems_$name.png'),
        );
      });

      testWidgets('text size 200 percent, $name', tags: ['golden'], (
        tester,
      ) async {
        await open(tester, const Size(360, 2150), textScale: 2);
        await expectLater(
          find.byType(Scaffold).first,
          matchesGoldenFile('goldens/settings_overview_large_text_$name.png'),
        );
      });
    }
  });
}
