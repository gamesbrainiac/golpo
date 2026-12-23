import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';

/// Usage: the user cancels the dialog
Future<void> theUserCancelsTheDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(removeCancelKey));
  await tester.pumpAndSettle();
}
