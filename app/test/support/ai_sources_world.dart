/// TEST ONLY: what the scenarios of several AI sources share: the player of
/// `recap_harness.dart` with two sources, and the way to their list and back.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'recap_harness.dart';

const firstSourceOrigin = 'https://192.168.1.20:11434';
const otherSourceOrigin = 'https://192.168.1.77:11434';

/// The player with the source `first`, in use, and the source `other`.
Future<void> openPlayerWithTwoSources(
  WidgetTester tester, {
  bool otherHasConsent = true,
}) async {
  await openRecapPlayer(tester, address: '$firstSourceOrigin/v1');
  await addRecapSource(
    tester,
    'other',
    address: '$otherSourceOrigin/v1',
    consent: otherHasConsent,
  );
}

/// Chooses the source [id] in the settings and opens the player again.
Future<void> chooseSourceInSettings(WidgetTester tester, String id) async {
  await tapRecap(tester, playerCloseKey);
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(aiServerLocation);
  await settleRecap(tester);
  await tapRecap(tester, aiSourceKey(id));
  await tapRecap(tester, miniPlayerOpenKey);
  expect(find.byType(FullScreenPlayer), findsOneWidget);
}
