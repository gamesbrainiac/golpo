import 'package:flutter_test/flutter_test.dart';

import '../support/update_ui_harness.dart';

/// Usage: a new version is announced
Future<void> aNewVersionIsAnnounced(WidgetTester tester) async {
  await startUpdateApp(tester);
  expect(find.text('Version 1.5.0 is available'), findsOneWidget);
}
