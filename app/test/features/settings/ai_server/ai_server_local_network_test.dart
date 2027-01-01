/// The permission of the system for the home network, explained first and a
/// refusal told from a server that is not there (add-book-summaries task 2.3).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart'
    show systemSettingsOpenerProvider;
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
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

  group('Android with a target that needs the permission', () {
    setUp(() => lab.network.now = LocalNetworkStatus.notAllowed);

    testWidgets('explains, then asks, then connects', (tester) async {
      await open(tester);
      await startAiTest(tester, homeAddress);
      expect(find.textContaining('"Nearby devices"'), findsOneWidget);
      // Nothing has happened yet.
      expect(lab.network.requests, 0);
      expect(lab.connected, isEmpty);
      expect(lab.store.items, isEmpty);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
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
      await startAiTest(tester, homeAddress);
      await answerAiExplanation(tester, aiLocalNetworkNotNowKey);
      expect(message(tester), aiLocalNetworkSkipped);
      expect(lab.network.requests, 0);
      expect(lab.connected, isEmpty);
      expect(lab.store.items, isEmpty);
      expect(find.byKey(aiServerUnsavedKey), findsOneWidget);
    });

    testWidgets('a refusal says so and leads to the settings', (tester) async {
      lab.network.afterRequest = LocalNetworkStatus.notAllowed;
      await open(tester);
      await startAiTest(tester, homeAddress);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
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

    for (final (name, key) in [
      ('stopped', aiServerStopKey),
      ('removed', aiServerRemoveKey),
    ]) {
      testWidgets('$name during the lookup: no explanation', (tester) async {
        final gate = Completer<void>();
        lab
          ..names['box.example'] = ['192.168.1.9']
          ..resolver.onLookup = () => gate.future;
        await seedAiServer(lab.store);
        await open(tester);
        await tester.enterText(
          find.byKey(aiServerAddressKey),
          'https://box.example/v1',
        );
        await tester.pumpAndSettle();
        await tapAi(tester, aiServerTestKey, settle: false);
        await tester.pump();
        expect(lab.resolver.asked, ['box.example']);
        await tester.ensureVisible(find.byKey(key));
        await tester.pump();
        await tester.tap(find.byKey(key));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        if (key == aiServerRemoveKey) {
          await tester.tap(find.byKey(aiServerRemoveYesKey));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        }
        gate.complete();
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(find.byKey(aiServerStopKey), findsNothing);
        expect(lab.network.requests, 0);
        expect(lab.connected, isEmpty);
        // The typed address was not saved after all.
        expect(lab.store.items.values, isNot(contains(contains('box'))));
        expect(lab.store.items.isEmpty, key == aiServerRemoveKey);
      });
    }

    testWidgets('a server on the internet is not asked about', (tester) async {
      lab.names['ai.example'] = ['8.8.8.8'];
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
      await startAiTest(tester, homeAddress);
      expect(find.textContaining('"Local Network"'), findsOneWidget);
      expect(lab.connected, isEmpty);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
      expect(message(tester), aiServerConnected(2));
      expect(lab.network.requests, 0);
      expect(lab.network.probed, isEmpty);
      await tapAi(tester, aiModelOptionKey('gemma4:12b'));
      // The same server again: iOS has asked by now.
      await testAiConnection(tester);
      expect(message(tester), aiServerConnected(2));
    }, variant: _iOS);

    testWidgets('a name that was not found is explained too', (tester) async {
      await open(tester);
      await startAiTest(tester, 'http://box.invalid/v1');
      expect(
        find.textContaining('may be in your home network'),
        findsOneWidget,
      );
      expect(lab.resolver.asked, ['box.invalid']);
      await answerAiExplanation(tester, aiLocalNetworkNotNowKey);
      expect(lab.connected, isEmpty);
    }, variant: _iOS);

    testWidgets('a refusal that iOS reports is told as one', (tester) async {
      lab
        ..down = true
        ..network.verdict = LocalNetworkVerdict.refused;
      await open(tester);
      await startAiTest(tester, homeAddress);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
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
      await startAiTest(tester, homeAddress);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
      expect(message(tester), aiServerConnected(2));
      expect(lab.connected, hasLength(2));
    }, variant: _iOS);

    testWidgets('where iOS says nothing, both reasons are named', (
      tester,
    ) async {
      lab.down = true;
      await open(tester);
      await startAiTest(tester, homeAddress);
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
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
      await startAiTest(tester, homeAddress);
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
      'ai.example': ['8.8.8.8'],
      'home.example': ['192.168.1.9'],
      'both.example': ['8.8.8.8', '2001:4860:4860::8888', '10.1.1.1'],
      'vpn.example': ['100.64.0.1'],
      'nas': ['192.168.1.8'],
      'intranet': ['8.8.4.4'],
    });
    for (final (typed, maybeHome, host) in [
      (homeAddress, true, '192.168.1.20'),
      ('https://10.0.0.5/v1', true, '10.0.0.5'),
      ('http://[fe80::1%25en0]:1/v1', true, 'fe80::1%en0'),
      ('http://[fd00::1]/v1', true, 'fd00::1'),
      ('https://nas.local/v1', true, 'nas.local'),
      ('http://nas/v1', true, '192.168.1.8'),
      ('https://home.example/v1', true, '192.168.1.9'),
      // Only the private one is ever handed on.
      ('https://both.example/v1', true, '10.1.1.1'),
      ('https://missing.example/v1', true, null),
      ('http://missing/v1', true, null),
      ('http://intranet/v1', false, null),
      ('https://ai.example/v1', false, null),
      ('https://vpn.example/v1', false, null),
      ('https://8.8.8.8/v1', false, null),
      ('http://127.0.0.1:11434/v1', false, null),
      ('http://[::1]/v1', false, null),
      ('http://localhost:11434/v1', false, null),
    ]) {
      expect(await homeHostOf(AiServerAddress.parse(typed), names), (
        maybeHome: maybeHome,
        host: host,
      ), reason: typed);
    }
    // On iOS looking up such a name brings up the question of the system.
    expect(names.asked, isNot(contains('nas.local')));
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

    test('a slow server is not asked twice', () async {
      const reached = LocalNetworkVerdict.reached;
      const down = AiServerFailure.cannotConnect;
      expect(await run(down, verdict: reached, retry: true), (down, 2));
      const slow = AiServerFailure.timeout;
      expect(await run(slow, verdict: reached, retry: true), (slow, 1));
    });
  });

  group('through the controller:', () {
    late ProviderContainer container;

    Future<AiServerController> app(String address) async {
      await seedAiServer(lab.store, address: address);
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: lab.overrides,
      );
      addTearDown(container.dispose);
      container.listen(summaryModelProvider, (_, _) {});
      await container.read(aiServerProvider.future);
      return container.read(aiServerProvider.notifier);
    }

    Matcher fails(AiServerFailure failure) => throwsA(
      isA<AiServerException>().having((e) => e.failure, 'failure', failure),
    );

    test('a text is never sent twice, the list of models may be', () async {
      lab
        ..answer = chatAnswer('A summary.')
        ..down = true
        ..network.verdict = LocalNetworkVerdict.reached
        ..network.onProbe = () async => lab.down = false;
      final controller = await app(homeAddress);
      final model = container.read(summaryModelProvider)!;
      await expectLater(
        model.answer(instruction: 'Summarise.', text: 'Chapter 1.'),
        fails(AiServerFailure.cannotConnect),
      );
      expect(lab.network.probed, hasLength(1));
      expect(lab.connected, hasLength(1));
      expect(lab.seen, isEmpty);

      lab
        ..answer = modelList(['a'])
        ..down = true;
      expect(await controller.listModels(firstAiSourceId), ['a']);
      expect(lab.connected, hasLength(3));
    });

    for (final (name, change) in [
      ('stopped', null),
      ('removed', (AiServerController c) => c.remove(firstAiSourceId)),
      (
        'changed',
        (AiServerController c) => c.saveServer(firstAiSourceId, homeAddress),
      ),
    ]) {
      test('a server $name during the lookup is not probed', () async {
        // The client looks names up by itself and finds none here.
        final gate = Completer<void>();
        final looking = Completer<void>();
        lab
          ..names['box.invalid'] = ['192.168.1.9']
          ..network.verdict = LocalNetworkVerdict.refused
          ..resolver.onLookup = () {
            looking.complete();
            return gate.future;
          };
        final controller = await app('http://box.invalid/v1');
        final stop = CancelToken();
        final outcome = expectLater(
          controller.listModels(firstAiSourceId, cancel: stop),
          fails(AiServerFailure.cancelled),
        );
        await looking.future;
        change == null ? stop.cancel() : await change(controller);
        await outcome;
        gate.complete();
        await pumpEventQueue();
        expect(lab.network.probed, isEmpty);
      });
    }

    test('an answer that changed after the client is judged anew', () async {
      final controller = await app('http://box.invalid/v1');
      lab.network.verdict = LocalNetworkVerdict.refused;
      lab.names['box.invalid'] = ['8.8.8.8'];
      await expectLater(
        controller.listModels(firstAiSourceId),
        fails(AiServerFailure.notFound),
      );
      expect(lab.network.probed, isEmpty);
      lab.names['box.invalid'] = ['8.8.8.8', '192.168.1.9'];
      await expectLater(
        controller.listModels(firstAiSourceId),
        fails(AiServerFailure.localNetworkRefused),
      );
      expect(lab.network.probed, ['192.168.1.9:80']);
    });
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
          await startAiTest(tester, homeAddress);
          await answerAiExplanation(tester, aiLocalNetworkGoKey);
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
      await startAiTest(tester, homeAddress);
      await shoot('question');
      await answerAiExplanation(tester, aiLocalNetworkGoKey);
      await shoot('refused');
    });
  }
}
