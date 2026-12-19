import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the user taps {'Cancel'} on the warning
Future<void> theUserTapsOnTheWarning(WidgetTester tester, String param1) async {
  expect(param1, 'Cancel', reason: 'only Cancel is stepped here');
  await tester.tap(find.byKey(signInWarningCancelKey));
  await signInScenario!.settle(tester);
}
