import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';

/// Usage: the confirmation has no sentence about downloads
Future<void> theConfirmationHasNoSentenceAboutDownloads(
  WidgetTester tester,
) async {
  expect(find.byKey(removeDialogKey), findsOneWidget);
  expect(find.byKey(removeDownloadsKey), findsNothing);
}
