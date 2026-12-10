import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: speed is {1.5}×
Future<void> speedIs(WidgetTester tester, num speed) async {
  await ensureBookLoaded(tester);
  final engine = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(playbackEngineProvider).requireValue;
  await engine.setSpeed(speed.toDouble());
  await settlePlayer(tester);
}
