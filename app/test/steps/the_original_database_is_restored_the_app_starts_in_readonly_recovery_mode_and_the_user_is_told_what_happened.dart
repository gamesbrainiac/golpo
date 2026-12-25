import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/recovery/library_open_problem.dart';

import '../support/library_checks.dart';

/// Usage: the original database is restored, the app starts in read-only recovery mode and the user is told what happened
Future<void>
theOriginalDatabaseIsRestoredTheAppStartsInReadonlyRecoveryModeAndTheUserIsToldWhatHappened(
  WidgetTester tester,
) async {
  expect(find.byKey(libraryRecoveryKey), findsOneWidget);
  expect(find.text(libraryRecoveryTitle), findsOneWidget);
  expect(find.textContaining('put back exactly as it was'), findsOneWidget);
  expect(find.text(libraryRecoveryDisabled), findsOneWidget);
  expectNoLibraryMutations();
}
