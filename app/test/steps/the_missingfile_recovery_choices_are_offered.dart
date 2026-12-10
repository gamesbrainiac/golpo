import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/open_book.dart';

/// Usage: the missing-file recovery choices are offered
Future<void> theMissingfileRecoveryChoicesAreOffered(
  WidgetTester tester,
) async {
  expect(find.byKey(missingFileDialogKey), findsOneWidget);
  expect(find.text('File missing'), findsWidgets);
  expect(find.byKey(missingFileLocateKey), findsOneWidget);
  expect(find.byKey(missingFileRemoveKey), findsOneWidget);
  expect(find.byKey(missingFileCancelKey), findsOneWidget);
}
