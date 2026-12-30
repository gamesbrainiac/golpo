import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';

import '../support/ai_server_harness.dart';
import 'the_user_tests_the_connection_to_a_server_in_the_home_network_and_the_system_wants_a_permission_for_it.dart';

/// Usage: the user refuses the permission of the system for the home network
Future<void> theUserRefusesThePermissionOfTheSystemForTheHomeNetwork(
  WidgetTester tester,
) async {
  await theUserTestsTheConnectionToAServerInTheHomeNetworkAndTheSystemWantsAPermissionForIt(
    tester,
  );
  final lab = await aiServerLab(tester);
  lab.network.afterRequest = LocalNetworkStatus.notAllowed;
  await answerAiExplanation(tester, aiLocalNetworkGoKey);
  expect(lab.network.requests, 1);
}
