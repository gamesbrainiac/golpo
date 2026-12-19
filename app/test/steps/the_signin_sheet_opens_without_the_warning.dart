import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the sign-in sheet opens without the warning
Future<void> theSigninSheetOpensWithoutTheWarning(WidgetTester tester) async {
  expect(find.byKey(signInWarningKey), findsNothing);
  expect(find.byKey(signInSheetKey), findsOneWidget);
  expect(signInScenario!.web.view.loads, hasLength(1));
}
