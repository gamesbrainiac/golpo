import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_storage_screen.dart';

/// Usage: the library storage view opens
Future<void> theLibraryStorageViewOpens(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.byKey(libraryStorageScreenKey), findsOneWidget);
}
