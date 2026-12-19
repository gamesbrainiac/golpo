import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: no page is loaded
Future<void> noPageIsLoaded(WidgetTester tester) async {
  final h = signInScenario!;
  expect(find.byKey(signInSheetKey), findsNothing);
  expect(h.web.views, isEmpty);
  expect(h.web.wipes, 0);
}
