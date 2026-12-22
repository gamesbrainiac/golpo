import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

/// Usage: the app version and build number are visible
Future<void> theAppVersionAndBuildNumberAreVisible(WidgetTester tester) async {
  // About is the last section of a list that builds lazily.
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('app-version')),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  expect(
    find.text('${testAppInfo.version} (${testAppInfo.buildNumber})'),
    findsOneWidget,
  );
}
