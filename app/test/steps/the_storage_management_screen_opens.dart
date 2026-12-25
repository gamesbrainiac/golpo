import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the storage management screen opens
Future<void> theStorageManagementScreenOpens(WidgetTester tester) async {
  expect(outcomeLocation(tester), AppRoutes.libraryStorage);
  expect(find.byType(LibraryStorageScreen), findsOneWidget);
}
