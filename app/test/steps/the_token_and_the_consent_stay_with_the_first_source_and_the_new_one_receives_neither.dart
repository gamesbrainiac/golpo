import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_server_harness.dart';
import '../support/player_ui_harness.dart' show appContainer;

/// Usage: the token and the consent stay with the first source and the new one receives neither
Future<void>
theTokenAndTheConsentStayWithTheFirstSourceAndTheNewOneReceivesNeither(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  final setup = appContainer(tester).read(aiServerProvider).value!;
  // The new one is in use, without a consent, so without a model.
  expect(setup.address!.host, '192.168.1.77');
  expect((setup.hasToken, setup.hasConsent), (false, false));
  expect(setup.model, isNull);
  expect(lab.connected, ['192.168.1.77:11434']);
  expect(lab.seen.single.authorization, isNull);
  // The first one has both, and the token is stored once.
  final first = AiServerSettings(
    SecureAiServerStore(lab.store, firstAiSourceId),
  );
  expect(
    (await first.token())!.headerFor(AiServerAddress.parse(homeAddress)),
    'Bearer $secretToken',
  );
  expect(await first.consent(), isNotNull);
  expect(
    lab.store.items.values.where((value) => value.contains(secretToken)),
    hasLength(1),
  );
  expect(setup.sourceOf(firstAiSourceId)!.hasConsent, isTrue);
}
