import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';

/// Usage: the user confirms the warning
Future<void> theUserConfirmsTheWarning(WidgetTester tester) async {
  await tester.tap(find.byKey(anyWebsiteConfirmKey));
  await tester.pumpAndSettle();
  expect(find.byKey(anyWebsiteDialogKey), findsNothing);
}
