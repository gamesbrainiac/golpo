import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: it has one {'Sign in'} action
Future<void> itHasOneAction(WidgetTester tester, String param1) async {
  final n = outcomeWorld.activeOf(DownloadNotificationType.attention).single;
  expect(n.actions.map((a) => a.label), [param1]);
}
