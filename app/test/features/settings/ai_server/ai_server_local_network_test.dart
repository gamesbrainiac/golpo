/// The permission of the system for the home network, explained first and a
/// refusal told from a server that is not there (add-book-summaries task 2.3).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart'
    show systemSettingsOpenerProvider;
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/notifications_off_world.dart'
    show RecordingSettingsOpener;
import '../../../support/real_font_harness.dart';
import '../../../support/shell_harness.dart';

const _iOS = TargetPlatformVariant({TargetPlatform.iOS});

void main() {
  setUpAll(useRealFonts);

  late AiServerLab lab;
  late RecordingSettingsOpener settings;
  setUp(() async {
    lab = await AiServerLab.start();
    settings = RecordingSettingsOpener();
  });

  Future<void> open(WidgetTester tester) => pumpGolpoApp(
    tester,
    location: aiServerLocation,
    overrides: [
      ...lab.overrides,
      systemSettingsOpenerProvider.overrideWithValue(settings),
    ],
  );

  String? message(WidgetTester tester) {
    final found = find.byKey(aiServerMessageKey);
    return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
  }

  final sheet = find.byKey(aiLocalNetworkSheetKey);

  /// Taps "Test connection" and stops at the explanation.
  Future<void> startTest(WidgetTester tester, String? address) async {
    if (address != null) {
      await tester.enterText(find.byKey(aiServerAddressKey), address);
      await tester.pumpAndSettle();
    }
    await tapAi(tester, aiServerTestKey, settle: false);
    for (var i = 0; i < 20 && sheet.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(sheet, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  }

  /// Agrees or not, and waits for the outcome.
  Future<void> choose(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pump();
    await untilAi(tester, () => find.byKey(aiServerStopKey).evaluate().isEmpty);
    await tester.pumpAndSettle();
  }

  group('Android with a target that needs the permission', () {
    setUp(() => lab.network.now = LocalNetworkStatus.notAllowed);

    testWidgets('explains, then asks, then connects', (tester) async {
      await open(tester);
      await startTest(tester, homeAddress);
      expect(find.textContaining('"Nearby devices"'), findsOneWidget);
      // Nothing has happened yet.
      expect(lab.network.requests, 0);
      expect(lab.connected, isEmpty);
      expect(lab.store.items, isEmpty);
      await choose(tester, aiLocalNetworkGoKey);
      expect(lab.network.requests, 1);
      expect(message(tester), aiServerConnected(2));
      expect(find.byKey(aiServerSystemSettingsKey), findsNothing);
      // Allowed now: not explained again.
      await tapAi(tester, aiModelOptionKey('gemma4:12b'));
      await testAiConnection(tester);
      expect(lab.network.requests, 1);
    });

    testWidgets('"Not now" asks, saves and connects nothing', (tester) async {
      await open(tester);
      await startTest(tester, homeAddress);
      await choose(tester, aiLocalNetworkNotNowKey);
      expect(message(tester), aiLocalNetworkSkipped);
      expect(lab.network.requests, 0);
      expect(lab.connected, isEmpty);
      expect(lab.store.items, isEmpty);
      expect(find.byKey(aiServerUnsavedKey), findsOneWidget);
    });

    testWidgets('a refusal says so and leads to the settings', (tester) async {
      lab.network.afterRequest = LocalNetworkStatus.notAllowed;
      await open(tester);
      await startTest(tester, homeAddress);
      await choose(tester, aiLocalNetworkGoKey);
      final said = message(tester)!;
      expect(said, aiServerFailureText(AiServerFailure.localNetworkRefused));
      expect(said, contains('not allowed'));
      expect(said, contains('"Nearby devices"'));
      expect(said, isNot(contains('found')));
      expect(lab.connected, isEmpty);
      await tapAi(tester, aiServerSystemSettingsKey);
      expect(settings.opened, 1);
      // Allowed in the settings: the next test just connects.
      lab.network.now = LocalNetworkStatus.allowed;
      await testAiConnection(tester);
      expect(message(tester), aiServerConnected(2));
      expect(find.byKey(aiServerSystemSettingsKey), findsNothing);
    });

    testWidgets('a server on the internet is not asked about', (tester) async {
      lab.names['ai.example'] = '8.8.8.8';
      await open(tester);
      await testAiConnection(tester, address: 'https://ai.example/v1');
      expect(lab.network.requests, 0);
      expect(
        message(tester),
        isNot(aiServerFailureText(AiServerFailure.localNetworkRefused)),
      );
      expect(find.byKey(aiServerSystemSettingsKey), findsNothing);
    });

    testWidgets('before a summary it is explained after the consent', (
      tester,
    ) async {
      await seedAiServer(lab.store, consent: false);
      await open(tester);
      final context = tester.element(find.byType(AiServerScreen));
      final model = summaryModelAfterConsent(context);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      await tapAi(tester, aiConsentYesKey);
      expect(sheet, findsOneWidget);
      await tapAi(tester, aiLocalNetworkGoKey);
      expect(await model, isNotNull);
      expect(lab.network.requests, 1);

      lab.network.now = LocalNetworkStatus.notAllowed;
      final refused = summaryModelAfterConsent(context);
      await tester.pumpAndSettle();
      await tapAi(tester, aiLocalNetworkNotNowKey);
      expect(await refused, isNull);
      expect(lab.connected, isEmpty);
    });
  });

  group('iOS', () {
    setUp(() => lab.network.now = LocalNetworkStatus.askedOnConnect);

    testWidgets('explains before the first connection to an address', (
      tester,
    ) async {
      await open(tester);
      await startTest(tester, homeAddress);
      expect(find.textContaining('"Local Network"'), findsOneWidget);
      expect(lab.connected, isEmpty);
      await choose(tester, aiLocalNetworkGoKey);
      expect(message(tester), aiServerConnected(2));
      expect(lab.network.requests, 0);
      expect(lab.network.probed, isEmpty);
      await tapAi(tester, aiModelOptionKey('gemma4:12b'));
      // The same server again: iOS has asked by now.
      await testAiConnection(tester);
      expect(message(tester), aiServerConnected(2));
    }, variant: _iOS);

    testWidgets('a refusal that iOS reports is told as one', (tester) async {
      lab
        ..down = true
        ..network.verdict = LocalNetworkVerdict.refused;
      await open(tester);
      await startTest(tester, homeAddress);
      await choose(tester, aiLocalNetworkGoKey);
      expect(lab.network.probed, ['192.168.1.20:11434']);
      expect(
        message(tester),
        aiServerFailureText(AiServerFailure.localNetworkRefused),
      );
      expect(message(tester), contains('"Local Network"'));
      expect(find.byKey(aiServerSystemSettingsKey), findsOneWidget);
    }, variant: _iOS);

    testWidgets('an answer given while it failed is used at once', (
      tester,
    ) async {
      lab
        ..down = true
        ..network.verdict = LocalNetworkVerdict.reached
        ..network.onProbe = () async => lab.down = false;
      await open(tester);
      await startTest(tester, homeAddress);
      await choose(tester, aiLocalNetworkGoKey);
      expect(message(tester), aiServerConnected(2));
      expect(lab.connected, hasLength(2));
    }, variant: _iOS);

    testWidgets('where iOS says nothing, both reasons are named', (
      tester,
    ) async {
      lab.down = true;
      await open(tester);
      await startTest(tester, homeAddress);
      await choose(tester, aiLocalNetworkGoKey);
      expect(
        message(tester),
        '${aiServerFailureText(AiServerFailure.cannotConnect)} '
        '${aiLocalNetworkMaybe(TargetPlatform.iOS)}',
      );
      expect(message(tester), contains('cannot always tell'));
      expect(find.byKey(aiServerSystemSettingsKey), findsOneWidget);
    }, variant: _iOS);

    testWidgets('waiting for the answer can be stopped', (tester) async {
      final never = Completer<void>();
      lab
        ..down = true
        ..network.onProbe = () => never.future;
      await open(tester);
      await startTest(tester, homeAddress);
      await tester.tap(find.byKey(aiLocalNetworkGoKey));
      await untilAi(tester, () => lab.network.probed.isNotEmpty);
      await tester.ensureVisible(find.byKey(aiServerStopKey));
      await tester.tap(find.byKey(aiServerStopKey));
      await untilAi(tester, () => message(tester) != null);
      expect(message(tester), aiServerFailureText(AiServerFailure.cancelled));
    }, variant: _iOS);
  });

  test('what counts as the home network', () async {
    final names = FakeNames({
      'ai.example': '8.8.8.8',
      'home.example': '192.168.1.9',
      'vpn.example': '100.64.0.1',
    });
    for (final (typed, host) in [
      (homeAddress, '192.168.1.20'),
      ('https://10.0.0.5/v1', '10.0.0.5'),
      ('http://[fe80::1%25en0]:1/v1', 'fe80::1%en0'),
      ('http://[fd00::1]/v1', 'fd00::1'),
      ('https://nas.local/v1', 'nas.local'),
      ('http://nas/v1', 'nas'),
      ('https://home.example/v1', '192.168.1.9'),
      ('https://ai.example/v1', null),
      ('https://vpn.example/v1', null),
      ('https://missing.example/v1', null),
      ('https://8.8.8.8/v1', null),
      ('http://127.0.0.1:11434/v1', null),
      ('http://[::1]/v1', null),
      ('http://localhost:11434/v1', null),
    ]) {
      expect(
        await homeHostOf(AiServerAddress.parse(typed), names),
        host,
        reason: typed,
      );
    }
    // On iOS looking up such a name brings up the question of the system.
    expect(names.asked, isNot(contains('nas.local')));
    expect(names.asked, isNot(contains('nas')));
  });

  group('the reason of a failed request:', () {
    final address = AiServerAddress.parse(homeAddress);

    Future<(Object?, int)> run(
      AiServerFailure failure, {
      LocalNetworkVerdict verdict = LocalNetworkVerdict.refused,
      bool retry = false,
    }) async {
      var asked = 0;
      final network = FakeLocalNetwork()..verdict = verdict;
      Object? error;
      try {
        await withLocalNetworkReason<void>(
          address,
          () async {
            asked++;
            throw AiServerException(failure);
          },
          access: network,
          resolver: FakeNames(const {}),
          cancel: CancelToken(),
          retry: retry,
        );
      } on AiServerException catch (e) {
        error = e.failure;
      }
      return (error, asked);
    }

    test('only what a refusal looks like is looked into', () async {
      for (final failure in AiServerFailure.values) {
        final looksLikeIt = {
          AiServerFailure.cannotConnect,
          AiServerFailure.notFound,
          AiServerFailure.timeout,
        }.contains(failure);
        expect(await run(failure), (
          looksLikeIt ? AiServerFailure.localNetworkRefused : failure,
          1,
        ), reason: failure.name);
      }
    });

    test(
      'a text is never sent twice, and a slow server not asked twice',
      () async {
        const reached = LocalNetworkVerdict.reached;
        const down = AiServerFailure.cannotConnect;
        expect(await run(down, verdict: reached), (down, 1));
        expect(await run(down, verdict: reached, retry: true), (down, 2));
        const slow = AiServerFailure.timeout;
        expect(await run(slow, verdict: reached, retry: true), (slow, 1));
      },
    );
  });

  group('fits every window:', () {
    for (final (name, size) in realFontWindows) {
      testWidgets('$name at 2.0', (tester) async {
        useRealFontWindow(tester, size, 2, Brightness.dark);
        device.sizeOverride = size;
        lab.network
          ..now = LocalNetworkStatus.notAllowed
          ..afterRequest = LocalNetworkStatus.notAllowed;
        await expectNoFrameworkErrors((_) async {
          await open(tester);
          await startTest(tester, homeAddress);
          await choose(tester, aiLocalNetworkGoKey);
          await tapAi(tester, aiServerSystemSettingsKey);
          expect(settings.opened, 1);
        });
      });
    }
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final mode = brightness.name;
    testWidgets('goldens, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone, size: const Size(390, 1100));
      lab.network
        ..now = LocalNetworkStatus.notAllowed
        ..afterRequest = LocalNetworkStatus.notAllowed;
      Future<void> shoot(String name) => expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/ai_server_local_network_${name}_$mode.png'),
      );
      await open(tester);
      await startTest(tester, homeAddress);
      await shoot('question');
      await choose(tester, aiLocalNetworkGoKey);
      await shoot('refused');
    });
  }
}
