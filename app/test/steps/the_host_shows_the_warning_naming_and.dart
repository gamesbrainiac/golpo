import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the host shows the warning naming {'Mock Store'} and {'accounts.example.org'}
Future<void> theHostShowsTheWarningNamingAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final h = signInScenario!;
  expect(find.byKey(signInWarningKey), findsOneWidget);
  expect(
    find.textContaining('Golpo has not verified $param1.'),
    findsOneWidget,
  );
  expect(find.text(param2), findsOneWidget);
  // Nothing is loaded before the user continues.
  expect(find.byKey(signInSheetKey), findsNothing);
  expect(h.web.views, isEmpty);
}
