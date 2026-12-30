import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';

/// Usage: the user dismisses the warning
///
/// With a tap outside; the widget tests cover Cancel and back too.
Future<void> theUserDismissesTheWarning(WidgetTester tester) async {
  await tester.tapAt(const Offset(4, 4));
  await tester.pumpAndSettle();
  expect(find.byKey(anyWebsiteDialogKey), findsNothing);
}
