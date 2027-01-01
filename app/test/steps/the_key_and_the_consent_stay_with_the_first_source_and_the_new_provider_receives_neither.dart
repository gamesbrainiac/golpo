import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_company_harness.dart';
import '../support/ai_server_harness.dart';
import '../support/player_ui_harness.dart' show appContainer;
import 'the_user_chooses_a_company_and_enters_a_key.dart' show companyKey;

/// Usage: the key and the consent stay with the first source and the new provider receives neither
Future<void>
theKeyAndTheConsentStayWithTheFirstSourceAndTheNewProviderReceivesNeither(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  final setup = appContainer(tester).read(aiServerProvider).value!;
  // The new one is in use, without a consent, so without a model.
  expect(setup.address, AiCompany.groq.address);
  expect((setup.hasToken, setup.hasConsent), (true, false));
  expect(setup.model, isNull);
  final call = scenarioCompany!.calls.single;
  expect(call.address, AiCompany.groq.address);
  expect(call.authorization, 'Bearer gsk-other-key');
  // The first one has both, and each is stored once.
  final first = AiServerSettings(
    SecureAiServerStore(lab.store, firstAiSourceId),
  );
  expect(
    (await first.token())!.headerFor(AiCompany.openAi.address),
    'Bearer $companyKey',
  );
  expect(await first.consent(), isNotNull);
  expect(
    lab.store.items.values.where((value) => value.contains(companyKey)),
    hasLength(1),
  );
  expect(setup.sourceOf(firstAiSourceId)!.hasConsent, isTrue);
}
