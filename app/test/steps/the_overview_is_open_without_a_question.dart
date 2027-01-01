import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: the overview is open without a question
Future<void> theOverviewIsOpenWithoutAQuestion(WidgetTester tester) async {
  expect(unsavedQuestion, findsNothing);
  expect(find.byType(SettingsScreen), findsOneWidget);
}
