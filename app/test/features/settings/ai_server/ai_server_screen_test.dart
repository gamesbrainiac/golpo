/// Settings > AI summaries (add-book-summaries task 2.2).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/ai_company_harness.dart';
import '../../../support/ai_server_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/player_ui_harness.dart' show appContainer;
import '../../../support/real_font_harness.dart';
import '../../../support/settings_section.dart';
import '../../../support/shell_harness.dart';

void main() {
  setUpAll(useRealFonts);

  late AiServerLab lab;
  setUp(() async => lab = await AiServerLab.start());

  String? message(WidgetTester tester) {
    final found = find.byKey(aiServerMessageKey);
    return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
  }

  String typed(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(aiServerAddressKey)).controller!.text;

  AiServerSetup setup(WidgetTester tester) =>
      appContainer(tester).read(aiServerProvider).value!;

  testWidgets('Settings has a row while no server is set up', (tester) async {
    useDevice(tester, phone, size: const Size(390, 4000));
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    expect(find.byKey(aiServerRowKey), findsOneWidget);
  });

  testWidgets('the row in Settings opens it, and nothing is connected', (
    tester,
  ) async {
    await pumpGolpoApp(
      tester,
      location: AppRoutes.settings,
      overrides: lab.overrides,
    );
    await openSettingsSection(tester, SettingsSection.aiSummaries);
    expect(find.text(aiServerIntro), findsOneWidget);
    // Without an address there is nothing to choose, agree to or remove.
    for (final key in [
      aiServerModelKey,
      aiServerContextKey,
      aiServerConsentShowKey,
      aiServerRemoveKey,
      aiServerPlainHttpKey,
      aiServerUnsavedKey,
    ]) {
      expect(find.byKey(key), findsNothing);
    }
    expect(lab.connected, isEmpty);
    await tapAi(tester, aiServerBackKey);
    expect(find.byKey(aiServerRowKey), findsOneWidget);
  });

  testWidgets('from nothing to a model, and kept over a restart', (
    tester,
  ) async {
    await openAiServerScreen(tester, lab);
    await testAiConnection(tester, address: homeAddress, token: secretToken);
    await tapAi(tester, aiModelOptionKey('gemma4:12b'));
    expect(find.text('gemma4:12b'), findsOneWidget);
    await tapAi(tester, aiServerContextKey);
    expect(find.text('4,096 tokens'), findsWidgets);
    expect(find.text('About 3,000 words'), findsOneWidget);
    await tapAi(tester, aiContextOptionKey(16384));
    expect(find.text('16,384 tokens'), findsOneWidget);
    await tapAi(tester, aiServerConsentShowKey);
    await tapAi(tester, aiConsentYesKey);
    expect(
      find.textContaining('sends text of your books to $homeOrigin'),
      findsOneWidget,
    );
    expect(setup(tester).model!.contextTokens, 16384);

    await tester.pumpWidget(const SizedBox.shrink());
    await openAiServerScreen(tester, lab);
    expect(typed(tester), homeAddress);
    expect(find.text('gemma4:12b'), findsOneWidget);
    expect(find.text('16,384 tokens'), findsOneWidget);
    expect(find.text(aiServerTokenSaved), findsOneWidget);
    expect(setup(tester).model, isNotNull);
  });

  testWidgets('a saved token is never shown, and is replaced or removed', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    expect(find.byKey(aiServerTokenKey), findsNothing);
    await tapAi(tester, aiServerTokenReplaceKey);
    final field = tester.widget<TextField>(find.byKey(aiServerTokenKey));
    expect(field.controller!.text, isEmpty);
    expect(field.obscureText, isTrue);
    expect((field.autocorrect, field.enableSuggestions), (false, false));
    expect(field.enableIMEPersonalizedLearning, isFalse);
    // Changing one's mind keeps it.
    await tester.enterText(find.byKey(aiServerTokenKey), 'another');
    await tapAi(tester, aiServerTokenKeepKey);
    expect(find.text(aiServerTokenSaved), findsOneWidget);
    await tapAi(tester, aiServerTokenReplaceKey);
    await testAiConnection(tester, token: 'another');
    expect(lab.seen.single.authorization, 'Bearer another');
    expect(find.text(aiServerTokenSaved), findsOneWidget);
    await tapAi(tester, aiServerTokenRemoveKey);
    expect(message(tester), aiServerTokenRemoved);
    expect(setup(tester).hasToken, isFalse);
    expect(find.byKey(aiServerTokenKey), findsOneWidget);
  });

  group('a company', () {
    const key = 'sk-company-key-4711';
    late FakeCompany company;
    setUp(() => company = FakeCompany(['gpt-5-mini', 'whisper-1']));

    Future<void> open(WidgetTester tester) {
      lab.connectorOverride = company.connect;
      return openAiServerScreen(tester, lab);
    }

    testWidgets('has no address field, and is kept over a restart', (
      tester,
    ) async {
      await open(tester);
      await tapAi(tester, aiServerProviderKey(AiCompany.openAi));
      expect(find.byKey(aiServerAddressKey), findsNothing);
      expect(find.byKey(aiServerPlainHttpKey), findsNothing);
      expect(find.text(aiServerKeyLabel), findsOneWidget);
      await testAiConnection(tester, token: key);
      expect(company.calls.single.authorization, 'Bearer $key');
      expect(
        setup(tester).address,
        AiCompany.forAddress(setup(tester).address)!.address,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester);
      expect(find.byKey(aiServerAddressKey), findsNothing);
      expect(find.text(aiServerKeyHeading), findsOneWidget);
      expect(find.text(aiServerTokenSaved), findsOneWidget);
    });

    testWidgets('needs a key before it connects', (tester) async {
      await open(tester);
      await tapAi(tester, aiServerProviderKey(AiCompany.groq));
      await tapAi(tester, aiServerTestKey);
      expect(message(tester), aiServerKeyNeeded);
      expect(company.calls, isEmpty);
      expect(lab.store.items, isEmpty);
    });

    testWidgets('switching the provider takes the key and the consent', (
      tester,
    ) async {
      await seedAiServer(
        lab.store,
        address: AiCompany.openAi.baseAddress,
        token: key,
      );
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.text(aiServerTokenSaved), findsOneWidget);
      await tapAi(tester, aiServerProviderKey(AiCompany.groq));
      // The saved key is not the one of the company shown.
      expect(find.text(aiServerTokenSaved), findsNothing);
      await testAiConnection(tester, token: 'gsk-other-key');
      expect(company.calls.single.authorization, 'Bearer gsk-other-key');
      expect(company.calls.single.address, AiCompany.groq.address);
      expect(setup(tester).hasConsent, isFalse);
      // The model went too, so the list asks for one.
      await tapAi(tester, aiModelOptionKey('gpt-5-mini'));
      // To a server of one's own: its address is typed.
      await tapAi(tester, aiServerProviderKey(null));
      expect(typed(tester), isEmpty);
      expect(find.byKey(aiServerTokenKey), findsOneWidget);
    });

    testWidgets('says that the pick is not saved until it is tested', (
      tester,
    ) async {
      await seedAiServer(lab.store);
      await open(tester);
      await tester.pumpAndSettle();
      Text? unsaved() {
        final found = find.byKey(aiServerUnsavedKey);
        return found.evaluate().isEmpty ? null : tester.widget<Text>(found);
      }

      await tapAi(tester, aiServerProviderKey(AiCompany.openAi));
      expect(
        unsaved()?.data,
        aiServerCompanyUnsaved(AiCompany.openAi, drops: true),
      );
      expect(unsaved()!.data, contains('OpenAI'));
      // Back to the saved server: nothing to save, and its address is back.
      await tapAi(tester, aiServerProviderKey(null));
      expect(typed(tester), homeAddress);
      expect(unsaved(), isNull);
      expect(find.text(aiServerTokenSaved), findsOneWidget);
      await tapAi(tester, aiServerProviderKey(AiCompany.groq));
      await testAiConnection(tester, token: 'gsk-key');
      expect(unsaved(), isNull);
    });

    testWidgets('an address of the company with another path is shown as '
        'the company and saved again with the right one', (tester) async {
      await seedAiServer(
        lab.store,
        address: 'https://api.openai.com/wrong/path',
        token: key,
      );
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(aiServerAddressKey), findsNothing);
      expect(find.byKey(aiServerUnsavedKey), findsOneWidget);
      await testAiConnection(tester);
      expect(setup(tester).address, AiCompany.openAi.address);
      expect(find.byKey(aiServerUnsavedKey), findsNothing);
      // The token and the consent stayed: it is the same origin.
      expect(company.calls.single.authorization, 'Bearer $key');
    });

    testWidgets('the same company with another path keeps token and consent', (
      tester,
    ) async {
      await seedAiServer(
        lab.store,
        address: 'https://api.openai.com/wrong/path',
        token: key,
        consent: false,
      );
      // What the first version stored: the origin alone.
      await SecureAiServerStore.before(lab.store)
          .writeConsent('https://api.openai.com:443');
      await open(tester);
      await tester.pumpAndSettle();
      final note = tester.widget<Text>(find.byKey(aiServerUnsavedKey)).data!;
      expect(note, aiServerCompanyUnsaved(AiCompany.openAi, drops: false));
      expect(note, isNot(contains('removes')));
      // Which is true: the token stays, and the old consent does not count.
      expect(setup(tester).hasToken, isTrue);
      expect(setup(tester).hasConsent, isFalse);
    });

    testWidgets('a company address typed as an own server becomes the '
        'company after saving', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      await testAiConnection(
        tester,
        address: 'https://api.openai.com/v1/x',
        token: key,
      );
      expect(find.byKey(aiServerAddressKey), findsNothing);
      expect(setup(tester).address, AiCompany.openAi.address);
      await tapAi(tester, aiModelOptionKey('gpt-5-mini'));
      await tapAi(tester, aiServerConsentShowKey);
      expect(find.text('Send text to OpenAI?'), findsOneWidget);
    });

    testWidgets('the consent of an address of the company names it', (
      tester,
    ) async {
      await seedAiServer(
        lab.store,
        address: 'https://api.openai.com/x',
        consent: false,
      );
      await open(tester);
      await tester.pumpAndSettle();
      await tapAi(tester, aiServerConsentShowKey);
      expect(find.text('Send text to OpenAI?'), findsOneWidget);
    });

    testWidgets('the error of the company has plain words', (tester) async {
      for (final failure in [
        AiServerFailure.notFound,
        AiServerFailure.cannotConnect,
        AiServerFailure.certificate,
        AiServerFailure.timeout,
        AiServerFailure.tokenRefused,
        AiServerFailure.limited,
        AiServerFailure.redirected,
        AiServerFailure.refused,
        AiServerFailure.tooLarge,
        AiServerFailure.invalidAnswer,
      ]) {
        final text = aiServerFailureText(failure, company: AiCompany.openAi);
        expect(text, isNot(contains('OLLAMA')), reason: '$failure');
        expect(text, isNot(contains('home network')), reason: '$failure');
        expect(text, isNot(contains(key)));
        expect(text.length, greaterThan(20));
      }
      final cut = aiServerFailureText(
        AiServerFailure.answerCutOff,
        company: AiCompany.openAi,
      );
      expect(cut, isNot(contains('context size of the server')));
      expect(cut, contains('model'));
      final forbidden = aiServerFailureText(
        AiServerFailure.tokenRefused,
        statusCode: 403,
        company: AiCompany.openAi,
      );
      expect(forbidden, contains('country'));
      expect(forbidden, contains('billing'));
      final refused = aiServerFailureText(
        AiServerFailure.refused,
        statusCode: 400,
        company: AiCompany.gemini,
      );
      expect(refused, contains('key'));
      expect(refused, contains('model'));
      expect(
        aiServerFailureText(AiServerFailure.limited, company: AiCompany.groq),
        contains('credit'),
      );
    });

    test('a refusal says what to do about it', () {
      String text(int? status) => aiServerFailureText(
        AiServerFailure.refused,
        statusCode: status,
        company: AiCompany.anthropic,
      );
      // Without a status the model itself declined, so the key is fine.
      expect(text(null), contains('declined'));
      expect(text(null), contains('another model'));
      expect(text(413), contains(aiServerContextLabel));
      for (final status in [500, 503, 529]) {
        expect(text(status), contains('overloaded'));
      }
      for (final status in [null, 413, 500, 529]) {
        expect(text(status), isNot(contains('key')), reason: '$status');
      }
      expect(text(400), contains('spending limit'));
      expect(text(400), contains('Use a key for one workspace'));
      expect(text(404), contains('name of the model'));
    });

    testWidgets('Anthropic needs no more than the others', (tester) async {
      company = FakeCompany(['claude-a', 'claude-b']);
      await open(tester);
      await tapAi(tester, aiServerProviderKey(AiCompany.anthropic));
      expect(find.byKey(aiServerAddressKey), findsNothing);
      expect(find.byKey(aiServerUnsavedKey), findsOneWidget);
      // Said where the key goes, and for this company only.
      final advice = find.textContaining('Use a key for one workspace');
      expect(advice, findsOneWidget);
      await tapAi(tester, aiServerProviderKey(AiCompany.openAi));
      expect(advice, findsNothing);
      await tapAi(tester, aiServerProviderKey(AiCompany.anthropic));
      await testAiConnection(tester, token: key);
      expect(company.calls.single.address, AiCompany.anthropic.address);
      expect(company.calls.single.authorization, 'Bearer $key');
      // The list is the company's, and none is chosen for the user.
      expect(setup(tester).modelName, isNull);
      await tapAi(tester, aiModelOptionKey('claude-b'));
      expect(setup(tester).modelName, 'claude-b');
      await tapAi(tester, aiServerConsentShowKey);
      expect(find.text('Send text to Anthropic?'), findsOneWidget);
      await tapAi(tester, aiConsentYesKey);
      expect(setup(tester).model, isNotNull);
      expect(find.byKey(aiServerUnsavedKey), findsNothing);
    });
  });

  testWidgets('an http address is warned about, an https one is not', (
    tester,
  ) async {
    await openAiServerScreen(tester, lab);
    Future<void> type(String text) async {
      await tester.enterText(find.byKey(aiServerAddressKey), text);
      await tester.pump();
    }

    await type(homeAddress);
    expect(find.byKey(aiServerPlainHttpKey), findsOneWidget);
    await type('http://nas.local:11434/v1');
    expect(find.byKey(aiServerPlainHttpKey), findsOneWidget);
    await type('https://ai.example/v1');
    expect(find.byKey(aiServerPlainHttpKey), findsNothing);
    for (final part in ['only at home', 'different device', 'https']) {
      expect(aiServerPlainHttpWarning, contains(part));
    }
  });

  testWidgets('says that an address is not saved, and what goes with it', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    String? unsaved() {
      final found = find.byKey(aiServerUnsavedKey);
      return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
    }

    expect(unsaved(), isNull);
    await tester.enterText(
      find.byKey(aiServerAddressKey),
      '$homeOrigin/api/v1',
    );
    await tester.pump();
    expect(unsaved(), aiServerUnsaved);
    await tester.enterText(
      find.byKey(aiServerAddressKey),
      'http://192.168.1.77:11434/v1',
    );
    await tester.pump();
    expect(unsaved(), aiServerUnsavedDropsToken);
    await testAiConnection(tester);
    expect(lab.connected, ['192.168.1.77:11434']);
    expect(lab.seen.single.authorization, isNull);
    // The model of the server before is gone, so the list asks for one.
    expect(find.byKey(aiModelSheetKey), findsOneWidget);
  });

  testWidgets('an address that cannot be used is said and not saved', (
    tester,
  ) async {
    await openAiServerScreen(tester, lab);
    for (final (typed, failure) in [
      ('', AiServerFailure.invalidAddress),
      ('nas', AiServerFailure.invalidAddress),
      ('http://8.8.8.8/v1', AiServerFailure.needsHttps),
    ]) {
      await testAiConnection(tester, address: typed);
      expect(message(tester), aiServerFailureText(failure), reason: typed);
    }
    await testAiConnection(tester, address: homeAddress, token: 'a b');
    expect(message(tester), aiServerFailureText(AiServerFailure.invalidToken));
    expect(lab.store.items, isEmpty);
    expect(lab.connected, isEmpty);
  });

  testWidgets('what the server says never reaches the screen', (tester) async {
    await openAiServerScreen(tester, lab);
    lab.answer = 'words of the server';
    for (final (status, failure) in [
      (200, AiServerFailure.invalidAnswer),
      (302, AiServerFailure.redirected),
      (403, AiServerFailure.tokenRefused),
      (404, AiServerFailure.refused),
      (500, AiServerFailure.refused),
    ]) {
      lab.status = status;
      await testAiConnection(tester, address: homeAddress);
      expect(message(tester), aiServerFailureText(failure, statusCode: status));
      expect(find.textContaining('words of the server'), findsNothing);
    }
    lab.down = true;
    await testAiConnection(tester);
    expect(message(tester), aiServerFailureText(AiServerFailure.cannotConnect));
    // It may only be switched off: the address is kept.
    expect(setup(tester).address!.origin, homeOrigin);
  });

  testWidgets('a server without a list: the name is typed', (tester) async {
    lab.answer = modelList([]);
    await openAiServerScreen(tester, lab);
    await testAiConnection(tester, address: homeAddress);
    expect(message(tester), aiServerNoModels);
    expect(find.byKey(aiModelSheetKey), findsNothing);
    await tapAi(tester, aiServerModelKey);
    expect(find.text(aiServerModelTypeOnly), findsOneWidget);
    for (final bad in ['  ', 'a' * 201, 'gem\u200bma']) {
      await tester.enterText(find.byKey(aiModelFieldKey), bad);
      await tapAi(tester, aiModelSaveKey);
      expect(find.text(aiServerModelInvalid), findsOneWidget);
    }
    await tester.enterText(find.byKey(aiModelFieldKey), ' my-model ');
    await tapAi(tester, aiModelSaveKey);
    expect(setup(tester).modelName, 'my-model');
  });

  testWidgets('a running test can be stopped', (tester) async {
    lab.hold = Completer();
    addTearDown(() => lab.hold!.complete());
    await openAiServerScreen(tester, lab);
    await tester.enterText(find.byKey(aiServerAddressKey), homeAddress);
    await tester.pumpAndSettle();
    await tapAi(tester, aiServerTestKey, settle: false);
    await tester.pump();
    await untilAi(tester, () => lab.seen.isNotEmpty);
    expect(find.text(aiServerTesting), findsOneWidget);
    expect(find.byKey(aiServerTestKey), findsNothing);
    await tester.ensureVisible(find.byKey(aiServerStopKey));
    await tester.tap(find.byKey(aiServerStopKey));
    await untilAi(tester, () => message(tester) != null);
    expect(message(tester), aiServerFailureText(AiServerFailure.cancelled));
    expect(find.byKey(aiServerTestKey), findsOneWidget);
  });

  testWidgets('the consent names the address and can be withdrawn', (
    tester,
  ) async {
    await seedAiServer(lab.store, consent: false);
    await openAiServerScreen(tester, lab);
    expect(find.text(aiServerConsentMissing), findsOneWidget);
    await tapAi(tester, aiServerConsentShowKey);
    expect(find.text(homeOrigin), findsOneWidget);
    for (final part in [
      'Only text up to where you have listened',
      'title',
      'author',
      'file names',
      'library',
      'position',
    ]) {
      expect(aiConsentNotSent, contains(part));
    }
    // Closed in another way: a no.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(setup(tester).hasConsent, isFalse);
    await tapAi(tester, aiServerConsentShowKey);
    await tapAi(tester, aiConsentYesKey);
    expect(setup(tester).model, isNotNull);
    await tapAi(tester, aiServerConsentWithdrawKey);
    expect(message(tester), aiServerConsentWithdrawn);
    expect(setup(tester).model, isNull);
    expect(find.byKey(aiServerConsentShowKey), findsOneWidget);
    expect(lab.connected, isEmpty);
  });

  testWidgets('a withdrawal that failed says so and can be tried again', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await tapAi(tester, aiServerConsentWithdrawKey);
    expect(message(tester), aiServerStorageFailed);
    expect(find.text(aiServerConsentStuck), findsOneWidget);
    expect(find.byKey(aiServerConsentShowKey), findsNothing);
    expect(setup(tester).model, isNull);
    await tapAi(tester, aiServerConsentWithdrawKey);
    expect(message(tester), aiServerConsentWithdrawn);
    expect(find.text(aiServerConsentMissing), findsOneWidget);
    expect(find.byKey(aiServerConsentWithdrawKey), findsNothing);
  });

  testWidgets('removing asks first, and then nothing is left', (tester) async {
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiServerRemoveKey);
    await tester.tap(find.text(aiServerCancel));
    await tester.pumpAndSettle();
    expect(lab.store.items, isNotEmpty);
    await tapAi(tester, aiServerRemoveKey);
    await tester.tap(find.byKey(aiServerRemoveYesKey));
    await tester.pumpAndSettle();
    expect(lab.store.items, isEmpty);
    expect(message(tester), aiServerRemoved);
    expect(typed(tester), isEmpty);
    expect(find.byKey(aiServerModelKey), findsNothing);
  });

  testWidgets('removing the server while it is tested says so in the end', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    final hold = lab.hold = Completer<void>();
    await openAiServerScreen(tester, lab);
    await tapAi(tester, aiServerTestKey, settle: false);
    await tester.pump();
    await untilAi(tester, () => lab.seen.isNotEmpty);
    await tester.ensureVisible(find.byKey(aiServerRemoveKey));
    await tester.pump();
    await tester.tap(find.byKey(aiServerRemoveKey));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(aiServerRemoveYesKey));
    await untilAi(tester, () => find.byKey(aiServerStopKey).evaluate().isEmpty);
    hold.complete();
    await tester.pumpAndSettle();
    expect(message(tester), aiServerRemoved);
    expect(lab.store.items, isEmpty);
  });

  testWidgets('a storage that is locked says so and can be tried again', (
    tester,
  ) async {
    await seedAiServer(lab.store);
    lab.store.failure = SecureStoreFailure.locked;
    await openAiServerScreen(tester, lab);
    expect(find.text(aiServerStorageFailed), findsOneWidget);
    lab.store.failure = null;
    await tapAi(tester, aiServerTryAgainKey);
    expect(typed(tester), homeAddress);
  });

  test('every failure says something of its own', () {
    final texts = {
      for (final failure in AiServerFailure.values)
        failure: aiServerFailureText(failure),
    };
    expect(texts.values.toSet(), hasLength(AiServerFailure.values.length));
    // What to do, in the ones the user can do something about.
    for (final (failure, advice) in [
      (AiServerFailure.cannotConnect, 'Check that it is running'),
      (AiServerFailure.tokenRefused, 'Enter the token'),
      (AiServerFailure.certificate, 'Check that the certificate'),
      (AiServerFailure.needsHttps, 'begins with https'),
      (AiServerFailure.redirected, 'Enter that address'),
    ]) {
      expect(texts[failure], contains(advice));
    }
    expect(aiServerNoModels, contains('Add a model'));
  });

  testWidgets('a screen reader hears names, values and outcomes', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await seedAiServer(lab.store);
    await openAiServerScreen(tester, lab);
    final row = tester.getSemantics(find.byKey(aiServerModelKey));
    expect(row.label, 'Model, gemma4:12b');
    expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final field = find.bySemanticsLabel(aiServerAddressLabel);
    expect(
      tester.getSemantics(field).getSemanticsData().flagsCollection.isTextField,
      isTrue,
    );
    await testAiConnection(tester);
    final outcome = tester
        .getSemantics(find.byKey(aiServerMessageKey))
        .getSemanticsData();
    expect(outcome.label, aiServerConnected(2));
    expect(outcome.flagsCollection.isLiveRegion, isTrue);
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
            await seedAiServer(lab.store, consent: false);
            await openAiServerScreen(tester, lab);
            await testAiConnection(tester);
            await tapAi(tester, aiServerModelKey);
            await tapAi(tester, aiModelOptionKey('qwen3.5:4b'));
            await tapAi(tester, aiServerContextKey);
            await tapAi(tester, aiContextOptionKey(1000000));
            expect(setup(tester).contextTokens, 1000000);
            await tapAi(tester, aiServerConsentShowKey);
            await tapAi(tester, aiConsentYesKey);
            await tapAi(tester, aiServerRemoveKey);
            await tapAi(tester, aiServerRemoveYesKey);
            expect(lab.store.items, isEmpty);
          });
        });
      }
    }
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final mode = brightness.name;

    Future<void> shoot(WidgetTester tester, String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ai_server_${name}_$mode.png'),
    );

    testWidgets('goldens, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone, size: const Size(390, 1100));
      await seedAiServer(lab.store, model: null, consent: false);
      await openAiServerScreen(tester, lab);
      await testAiConnection(tester);
      await shoot(tester, 'models');
      await tapAi(tester, aiModelOptionKey('gemma4:12b'));
      await shoot(tester, 'phone');
      await tapAi(tester, aiServerConsentShowKey);
      await shoot(tester, 'consent');
    });

    testWidgets('goldens, first time, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await openAiServerScreen(tester, lab);
      await testAiConnection(tester, address: 'http://8.8.8.8/v1');
      await shoot(tester, 'refused');
    });

    testWidgets('goldens, company, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone, size: const Size(390, 1100));
      lab.connectorOverride = FakeCompany(['gpt-5-mini']).connect;
      await seedAiServer(
        lab.store,
        address: AiCompany.openAi.baseAddress,
        model: 'gpt-5-mini',
        consent: false,
      );
      await openAiServerScreen(tester, lab);
      await tester.pumpAndSettle();
      await shoot(tester, 'company');
    });

    testWidgets('goldens, tablet, $mode', tags: ['golden'], (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, tablet, landscape: true);
      await seedAiServer(lab.store);
      await openAiServerScreen(tester, lab);
      await tapAi(tester, aiServerContextKey);
      await shoot(tester, 'tablet_context');
    });

    testWidgets(
      'goldens, sizes on a small phone at 200%, $mode',
      tags: ['golden'],
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        useDevice(tester, phone, size: const Size(320, 568), textScale: 2);
        await seedAiServer(lab.store);
        await SecureAiServerStore.before(lab.store).writeContextTokens(1000000);
        await openAiServerScreen(tester, lab);
        await tapAi(tester, aiServerContextKey);
        await tester.ensureVisible(find.byKey(aiContextOptionKey(1000000)));
        await tester.pumpAndSettle();
        await shoot(tester, 'small_phone_context');
      },
    );

    testWidgets(
      'goldens, Anthropic, 320 points at 200%, $mode',
      tags: ['golden'],
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        useDevice(tester, phone, size: const Size(320, 2700), textScale: 2);
        await openAiServerScreen(tester, lab);
        await tapAi(tester, aiServerProviderKey(AiCompany.anthropic));
        await shoot(tester, 'anthropic_key');
      },
    );

    testWidgets('goldens, 320 points at 200%, $mode', tags: ['golden'], (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      useDevice(tester, phone, size: const Size(320, 3000), textScale: 2);
      await seedAiServer(lab.store);
      await openAiServerScreen(tester, lab);
      await shoot(tester, 'large_text');
    });
  }
}
