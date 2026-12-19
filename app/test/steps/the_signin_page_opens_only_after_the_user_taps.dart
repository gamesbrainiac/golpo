import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the sign-in page opens only after the user taps {'Continue to sign in'}
Future<void> theSigninPageOpensOnlyAfterTheUserTaps(
  WidgetTester tester,
  String param1,
) async {
  final h = signInScenario!;
  expect(h.web.views, isEmpty, reason: 'no page before the tap');
  expect(find.text(param1), findsOneWidget);
  await tester.pump(signInWarningArmDelay);
  await tester.tap(find.byKey(signInWarningContinueKey));
  await tester.pumpAndSettle();
  expect(find.byKey(signInWarningKey), findsNothing);
  expect(find.byKey(signInSheetKey), findsOneWidget);
  expect(h.web.view.loads, hasLength(1));
}
