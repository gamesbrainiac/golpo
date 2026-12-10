import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: the global default becomes the chosen speed
///
/// The chosen speed is the 1.5× that "the speed picker is open" picked.
Future<void> theGlobalDefaultBecomesTheChosenSpeed(WidgetTester tester) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  final engine = container.read(playbackEngineProvider).requireValue;
  await settlePlayer(tester);
  expect(engine.defaultSpeed, 1.5);
  final store = await container.read(playbackSettingsStoreProvider.future);
  expect((await store.defaultSpeed()).value, 1.5);
}
