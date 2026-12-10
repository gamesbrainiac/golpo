import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';

/// Usage: the route changes
///
/// Audio falls back to the phone speaker, the output that remains.
Future<void> theRouteChanges(WidgetTester tester) async {
  testPlayer.routes.route = OutputRoute.phoneSpeaker;
  await tester.pumpAndSettle();
}
