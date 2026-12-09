import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: I see no error message
///
/// No snackbar, banner or text that reports a problem is on screen.
Future<void> iSeeNoErrorMessage(WidgetTester tester) async {
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(MaterialBanner), findsNothing);
  expect(find.textContaining('Could not'), findsNothing);
  expect(find.textContaining('error'), findsNothing);
  expect(tester.takeException(), isNull);
}
