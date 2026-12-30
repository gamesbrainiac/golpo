import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user tests the connection to a server in the home network and the system wants a permission for it
Future<void>
theUserTestsTheConnectionToAServerInTheHomeNetworkAndTheSystemWantsAPermissionForIt(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  lab.network.now = LocalNetworkStatus.notAllowed;
  await openAiServerScreen(tester, lab);
  await startAiTest(tester, homeAddress);
}
