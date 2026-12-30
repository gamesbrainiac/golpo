import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';

import '../support/ai_server_harness.dart';
import 'the_user_tests_the_connection_to_a_server_in_the_home_network_and_the_system_wants_a_permission_for_it.dart';

/// Usage: the user answers the explanation of the home network with {'Not now'}
Future<void> theUserAnswersTheExplanationOfTheHomeNetworkWith(
  WidgetTester tester,
  String param1,
) async {
  await theUserTestsTheConnectionToAServerInTheHomeNetworkAndTheSystemWantsAPermissionForIt(
    tester,
  );
  expect(
    find.descendant(
      of: find.byKey(aiLocalNetworkNotNowKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
  await answerAiExplanation(tester, aiLocalNetworkNotNowKey);
}
