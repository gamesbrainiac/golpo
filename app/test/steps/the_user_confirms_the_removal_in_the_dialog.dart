import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';

/// Usage: the user confirms the removal in the dialog
Future<void> theUserConfirmsTheRemovalInTheDialog(WidgetTester tester) async {
  await tester.pump(removeConfirmArmDelay + const Duration(milliseconds: 50));
  await tester.tap(find.byKey(removeConfirmKey));
  await tester.pumpAndSettle();
}
