import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app version and build number are visible
Future<void> theAppVersionAndBuildNumberAreVisible(WidgetTester tester) async {
  expect(
    find.text('${testAppInfo.version} (${testAppInfo.buildNumber})'),
    findsOneWidget,
  );
}
