import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

Future<void> theTextOpens(WidgetTester tester) async {
  expect(readerShowing, isTrue);
  expect(playerTextScenario.opens, greaterThan(0));
}
