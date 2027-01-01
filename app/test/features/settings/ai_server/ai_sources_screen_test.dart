/// Settings > AI summaries with several sources (add-book-summaries task 7.5).
@Timeout(Duration(seconds: 30))
library;

import 'dart:ui' show CheckedState;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_section.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/fake_ai_connector.dart';
import '../../../support/player_ui_harness.dart' show appContainer;
import '../../../support/real_font_harness.dart';
import '../../../support/shell_harness.dart';

const _secondAddress = 'https://nas.example/v1';
const _otherAddress = 'https://ai.example/v1';

void main() {
  setUpAll(useRealFonts);

  late AiServerLab lab;
  setUp(() async => lab = await AiServerLab.start());

  AiServerSetup setup(WidgetTester tester) =>
      appContainer(tester).read(aiServerProvider).value!;
  String? message(WidgetTester tester, Key key) {
    final found = find.byKey(key);
    return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
  }

  /// `home`, in use, and two accounts at the same address, one of which lacks a
  /// model and the consent.
  Future<void> seedThree() async {
    Future<void> seed(
      String id,
      String address,
      String name,
      String? model, {
      bool inUse = false,
      bool consent = true,
    }) => seedAiSource(
      lab.store,
      lab.settings,
      id,
      address: address,
      name: name,
      model: model,
      inUse: inUse,
      consent: consent,
    );
    await seed('home', homeAddress, '192.168.1.20', 'gemma4:12b', inUse: true);
    await seed('work', _otherAddress, 'ai.example', 'qwen3.5:27b');
    await seed('mine', _otherAddress, 'ai.example (2)', null, consent: false);
  }

  testWidgets('one source is the whole page, with a way to add another', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiServerAddressKey), findsOneWidget);
    expect(find.byKey(aiSourceAddKey), findsOneWidget);
    expect(find.byType(AiSourcesView), findsNothing);
    for (final key in [aiSourceNameRowKey, aiSourceUseKey]) {
      expect(find.byKey(key), findsNothing);
    }
    expect(find.text(aiAheadOnlyInUse), findsNothing);
  });

  testWidgets('without a source there is nothing to add to', (tester) async {
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiServerAddressKey), findsOneWidget);
    expect(find.byKey(aiSourceAddKey), findsNothing);
  });

  testWidgets('adding a second one: the page becomes a list, and one tap '
      'chooses', (tester) async {
    await seedAiServer(lab.store);
    lab.connectorOverride = FakeAiConnector(['qwen3.5:27b']).connect;
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiSourceAddKey);
    expect(find.text(aiSourceAdd), findsOneWidget);
    await testAiConnection(tester, address: _otherAddress, token: 'sk-other');
    await tapAi(tester, aiModelOptionKey('qwen3.5:27b'));
    // Its page has its name now, and says that it is not the one in use.
    expect(find.text(aiSourceNotInUse), findsOneWidget);
    expect(find.text('ai.example'), findsWidgets);
    expect(setup(tester).inUse!.id, firstAiSourceId);
    await tapAi(tester, aiServerBackKey);
    expect(find.byType(AiSourcesView), findsOneWidget);
    expect(find.text(aiSourceInUse), findsOneWidget);
    final added = setup(tester).sources.last.id;
    await tapAi(tester, aiSourceKey(added));
    expect(setup(tester).inUse!.id, added);
    expect(find.text(aiSourceInUse), findsOneWidget);
    await tapAi(tester, aiServerBackKey);
  });

  testWidgets('each opens its own page, and a change there is only its', (
    tester,
  ) async {
    await seedThree();
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiSourceOpenKey('mine'));
    expect(find.text('ai.example (2)'), findsWidgets);
    expect(find.text(aiServerModelNone), findsOneWidget);
    expect(find.text(aiAheadOnlyInUse), findsOneWidget);
    await tapAi(tester, aiServerContextKey);
    await tapAi(tester, aiContextOptionKey(131072));
    await tapAi(tester, aiAheadSwitchKey);
    // The question says which of the two it is about.
    await tapAi(tester, aiServerConsentShowKey);
    expect(find.text(aiConsentSource('ai.example (2)')), findsOneWidget);
    await tapAi(tester, aiConsentYesKey);
    final now = setup(tester);
    final mine = now.sourceOf('mine')!;
    expect((mine.contextTokens, mine.isPreparing), (131072, true));
    expect(mine.hasConsent, isTrue);
    for (final other in [now.sourceOf('home')!, now.sourceOf('work')!]) {
      expect((other.contextTokens, other.isPreparing), (4096, false));
    }
    await tapAi(tester, aiServerConsentWithdrawKey);
    expect(setup(tester).sourceOf('work')!.hasConsent, isTrue);
    await tapAi(tester, aiSourceUseKey);
    expect(setup(tester).inUse!.id, 'mine');
    expect(find.text(aiSourceInUse), findsOneWidget);
    expect(find.byKey(aiSourceUseKey), findsNothing);
  });

  testWidgets('a name is changed, and none is there twice', (tester) async {
    await seedThree();
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiSourceOpenKey('mine'));
    await tapAi(tester, aiSourceNameRowKey);
    Future<void> type(String name) async {
      await tester.enterText(find.byKey(aiSourceNameFieldKey), name);
      await tapAi(tester, aiSourceNameSaveKey);
    }

    await type('ai.example');
    expect(find.text(aiSourceNameTaken), findsOneWidget);
    for (final bad in ['a' * 61, 'a\u202eb']) {
      await type(bad);
      expect(find.text(aiSourceNameInvalid), findsOneWidget);
    }
    await type(' Private account ');
    expect(find.byKey(aiSourceNameSheetKey), findsNothing);
    expect(setup(tester).sourceOf('mine')!.name, 'Private account');
    await tapAi(tester, aiSourceNameRowKey);
    await type('');
    expect(setup(tester).sourceOf('mine')!.name, 'ai.example (2)');
  });

  testWidgets('removing the one in use leaves none, until one is chosen', (
    tester,
  ) async {
    await seedThree();
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiSourceOpenKey('home'));
    await tapAi(tester, aiServerRemoveKey);
    expect(find.textContaining(aiSourceRemoveInUse), findsOneWidget);
    await tester.tap(find.byKey(aiServerRemoveYesKey));
    await tester.pumpAndSettle();
    expect(find.byType(AiSourcesView), findsOneWidget);
    expect(find.byKey(aiSourceKey('home')), findsNothing);
    expect(message(tester, aiSourcesNoneKey), aiSourcesNoneInUse);
    await tapAi(tester, aiSourceOpenKey('mine'));
    await tapAi(tester, aiServerRemoveKey);
    expect(find.textContaining(aiSourceRemoveInUse), findsNothing);
    await tester.tap(find.byKey(aiServerRemoveYesKey));
    await tester.pumpAndSettle();
    // One is left, which nobody has chosen: it is still a list.
    expect(message(tester, aiSourcesNoneKey), aiSourcesNoneInUse);
    await tapAi(tester, aiSourceKey('work'));
    expect(setup(tester).inUse!.id, 'work');
    expect(find.byType(AiSourcesView), findsNothing);
    expect(find.text(aiServerTokenSaved), findsOneWidget);
  });

  testWidgets('a removal that failed is said and can be repeated', (
    tester,
  ) async {
    await seedThree();
    await openAiServerScreen(tester, lab);
    void failDelete() => lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await tapAi(tester, aiSourceOpenKey('home'));
    failDelete();
    await tapAi(tester, aiServerRemoveKey);
    await tester.tap(find.byKey(aiServerRemoveYesKey));
    await tester.pumpAndSettle();
    expect(find.text(aiSourceRemovalUnfinished), findsOneWidget);
    expect(find.byKey(aiServerTestKey), findsNothing);
    await tapAi(tester, aiServerBackKey);
    expect(find.text(aiSourceRemovalUnfinished), findsOneWidget);
    expect(find.byKey(aiSourceKey('home')), findsNothing);
    failDelete();
    await tapAi(tester, aiSourceRemoveAgainKey('home'));
    expect(find.text(aiSourceRemovalUnfinished), findsOneWidget);
    await tapAi(tester, aiSourceRemoveAgainKey('home'));
    expect(find.text(aiSourceRemovalUnfinished), findsNothing);
    expect(setup(tester).sources.map((s) => s.id), ['work', 'mine']);
  });

  testWidgets('a choice that cannot be read back is said', (tester) async {
    await seedThree();
    await openAiServerScreen(tester, lab);
    lab.settings.failWrites = true;
    await tapAi(tester, aiSourceKey('work'));
    expect(message(tester, aiSourcesMessageKey), isNotEmpty);
    expect(setup(tester).inUse!.id, 'home');
    expect(setup(tester).model, isNotNull);
    lab.settings.failWrites = false;
    await tapAi(tester, aiSourceKey('work'));
    expect(message(tester, aiSourcesMessageKey), isNull);
    expect(setup(tester).inUse!.id, 'work');
  });

  // What an earlier version stored for an address of its own list: a name
  // that is not the host, and a consent in another form.
  testWidgets('a source stored by an earlier version is one like any other', (
    tester,
  ) async {
    const address = 'https://api.cloudwriter.example/v1';
    await seedAiSource(
      lab.store,
      lab.settings,
      'old',
      address: address,
      name: 'Cloudwriter',
      model: 'writer-1',
      contextTokens: 131072,
      inUse: true,
    );
    await SecureAiServerStore(
      lab.store,
      'old',
    ).writeConsent('https://api.cloudwriter.example:443#company=cloudwriter');
    final connector = FakeAiConnector(['writer-1']);
    lab.connectorOverride = connector.connect;
    await openAiServerScreen(tester, lab);
    expect(
      tester.widget<TextField>(find.byKey(aiServerAddressKey)).controller!.text,
      address,
    );
    expect(find.text(aiServerTokenSaved), findsOneWidget);
    expect(find.text('writer-1'), findsOneWidget);
    expect(find.text('131,072 tokens'), findsOneWidget);
    expect(setup(tester).inUse!.name, 'Cloudwriter');
    // That question had other words: it is asked again before any text goes.
    expect(setup(tester).model, isNull);
    expect(find.text(aiServerConsentMissing), findsOneWidget);
    await tapAi(tester, aiServerConsentShowKey);
    await tapAi(tester, aiConsentYesKey);
    expect(setup(tester).model!.name, 'writer-1');
    await testAiConnection(tester);
    expect(connector.calls.single.authorization, 'Bearer $secretToken');
    await tapAi(tester, aiServerRemoveKey);
    await tapAi(tester, aiServerRemoveYesKey);
    expect(setup(tester).sources, isEmpty);
    expect(lab.store.items, isEmpty);
  });

  testWidgets('the page of a source that is gone says so', (tester) async {
    await pumpGolpoApp(
      tester,
      location: aiSourceLocation('nobody'),
      overrides: lab.overrides,
    );
    expect(find.text(aiSourceGone), findsOneWidget);
    await tapAi(tester, aiServerBackKey);
    expect(find.byKey(aiServerAddressKey), findsOneWidget);
  });

  testWidgets('a screen reader hears which one is in use, and where each '
      'button leads', (tester) async {
    final handle = tester.ensureSemantics();
    await seedThree();
    await openAiServerScreen(tester, lab);
    SemanticsData of(String id) =>
        tester.getSemantics(find.byKey(aiSourceKey(id))).getSemanticsData();
    final home = of('home');
    expect(home.label, '192.168.1.20\ngemma4:12b\n$aiSourceInUse');
    expect(home.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(home.flagsCollection.isChecked, CheckedState.isTrue);
    expect(of('work').flagsCollection.isChecked, CheckedState.isFalse);
    expect(of('work').hasAction(SemanticsAction.tap), isTrue);
    expect(of('mine').label, 'ai.example (2)\n$aiSourceNoModel');
    for (final name in ['192.168.1.20', 'ai.example', 'ai.example (2)']) {
      expect(find.byTooltip(aiSourceOpen(name)), findsOneWidget);
    }
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('fits every window:', () {
    for (final (name, size) in realFontWindows) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$name at $scale', (tester) async {
          useRealFontWindow(tester, size, scale, Brightness.dark);
          device.sizeOverride = size;
          await expectNoFrameworkErrors((_) async {
            await seedThree();
            await seedAiSource(
              lab.store,
              lab.settings,
              'long',
              address: 'https://${'a-very-long-name.' * 8}example/v1',
            );
            await openAiServerScreen(tester, lab);
            await tapAi(tester, aiSourceKey('work'));
            await tapAi(tester, aiSourceOpenKey('long'));
            await tapAi(tester, aiSourceNameRowKey);
            await tester.enterText(find.byKey(aiSourceNameFieldKey), 'x' * 61);
            await tapAi(tester, aiSourceNameSaveKey);
            await tester.enterText(find.byKey(aiSourceNameFieldKey), 'Short');
            await tapAi(tester, aiSourceNameSaveKey);
            await tapAi(tester, aiServerConsentWithdrawKey);
            await tapAi(tester, aiServerConsentShowKey);
            await tapAi(tester, aiConsentNoKey);
            await tapAi(tester, aiServerRemoveKey);
            await tapAi(tester, aiServerRemoveYesKey);
            await tapAi(tester, aiSourceAddKey);
            expect(find.byKey(aiServerAddressKey), findsOneWidget);
          });
        });
      }
    }
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final mode = brightness.name;

    Future<void> shoot(WidgetTester tester, String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ai_sources_${name}_$mode.png'),
    );

    testWidgets('goldens, phone, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone);
      await seedThree();
      await openAiServerScreen(tester, lab);
      await shoot(tester, 'phone');
      await tapAi(tester, aiSourceOpenKey('mine'));
      await shoot(tester, 'page');
      await tapAi(tester, aiSourceNameRowKey);
      await shoot(tester, 'name');
    });

    testWidgets('goldens, none in use, $mode', tags: ['golden'], (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone);
      await seedThree();
      await openAiServerScreen(tester, lab);
      lab.store.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      await appContainer(tester)
          .read(aiServerProvider.notifier)
          .remove('home')
          .then((_) {}, onError: (_) {});
      await tester.pumpAndSettle();
      await shoot(tester, 'none');
    });

    testWidgets('goldens, tablet, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, tablet, landscape: true);
      await seedThree();
      await openAiServerScreen(tester, lab);
      await shoot(tester, 'tablet');
    });

    testWidgets('goldens, 320 points at 200%, $mode', tags: ['golden'], (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone, size: const Size(320, 1500), textScale: 2);
      await seedThree();
      await seedAiSource(
        lab.store,
        lab.settings,
        'nas',
        address: _secondAddress,
        name: 'The computer in the study',
      );
      await openAiServerScreen(tester, lab);
      await shoot(tester, 'large_text');
      await tapAi(tester, aiSourceOpenKey('mine'));
      await shoot(tester, 'page_large_text');
    });
  }
}
