import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show Navigator;

import '../support/outcome_notification_harness.dart';

/// Usage: tapping its body opens the Downloads tab
Future<void> tappingItsBodyOpensTheDownloadsTab(WidgetTester tester) async {
  final world = outcomeWorld;
  for (final n in world.activeOf(DownloadNotificationType.attention)) {
    GoRouter.of(tester.element(find.byType(Navigator).first))
        .go(AppRoutes.settings);
    await tester.pumpAndSettle();
    await tapOutcomeBody(tester, n);
    expect(outcomeLocation(tester), AppRoutes.downloads, reason: n.title);
  }
  expect(world.accounts.signIns, isEmpty);
}
