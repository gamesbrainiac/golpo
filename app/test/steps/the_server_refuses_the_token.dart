import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/ai_server_harness.dart';

/// Usage: the server refuses the token
Future<void> theServerRefusesTheToken(WidgetTester tester) async {
  final lab = await aiServerLab(tester)
    ..status = 401
    // As some servers do, it repeats the token in its answer.
    ..answer = jsonEncode({'error': 'invalid key $secretToken'});
  await openAiServerScreen(tester, lab);
  await testAiConnection(tester, address: homeAddress, token: secretToken);
  expect(lab.seen.single.authorization, 'Bearer $secretToken');
}
