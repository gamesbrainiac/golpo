import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';

import '../support/ai_server_harness.dart';

/// Usage: the server cannot be reached and the system does not say whether it refused
Future<void> theServerCannotBeReachedAndTheSystemDoesNotSayWhetherItRefused(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester)
    ..down = true;
  lab.network.now = LocalNetworkStatus.unknown;
  await openAiServerScreen(tester, lab);
  await testAiConnection(tester, address: homeAddress);
}
