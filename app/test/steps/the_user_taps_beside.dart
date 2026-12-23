import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';

import '../support/downloads_harness.dart';

/// Usage: the user taps {'Try again'} beside {'Manage storage'}
Future<void> theUserTapsBeside(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await openDownloadsTab(tester);
  // "Manage storage" is there, and so is the action beside it.
  expect(find.text(param2), findsOneWidget);
  final id = downloadsScenario.controller.current.single.id;
  await tester.tap(find.byKey(downloadControlKey(id, 'try-again')));
  await tester.pump();
  expect(find.text(param1), findsOneWidget);
}
