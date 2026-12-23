import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the entry shows {'Needs attention: Check this plugin\'s settings'} with the action {'Plugin settings'}
Future<void> theEntryShowsWithTheAction(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final parts = param1.split(': ');
  for (final text in parts) {
    expect(find.text(text), findsWidgets);
  }
  expect(find.text(param2), findsOneWidget);
  expect(downloadsScenario.controller.current, hasLength(1));
}
