import 'package:flutter_test/flutter_test.dart';

import '../support/listening_large_text.dart';

/// Usage: each state of the Text tab and the switch is shown
Future<void> eachStateOfTheTextTabAndTheSwitchIsShown(
  WidgetTester tester,
) async {
  final check = largeTextCheck;
  await check.showTextTab(tester);
  await check.showSwitch(tester);
}
