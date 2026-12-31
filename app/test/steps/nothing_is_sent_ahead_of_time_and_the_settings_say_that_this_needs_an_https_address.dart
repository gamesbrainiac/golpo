import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:material_ui/material_ui.dart';

import '../support/recap_harness.dart';

/// Usage: nothing is sent ahead of time, and the settings say that this needs an HTTPS address
Future<void>
nothingIsSentAheadOfTimeAndTheSettingsSayThatThisNeedsAnHttpsAddress(
  WidgetTester tester,
) async {
  expect(recapWorld.asked, isEmpty);
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(aiServerLocation);
  await settleRecap(tester);
  expect(aiAheadNeedsHttps, contains('https address'));
  expect(find.text(aiAheadNeedsHttps), findsOneWidget);
}
