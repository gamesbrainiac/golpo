import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_folder_screen.dart';

/// Usage: the user taps the back control
Future<void> theUserTapsTheBackControl(WidgetTester tester) async {
  await tester.tap(find.byKey(libraryBackKey));
  await tester.pumpAndSettle();
}
