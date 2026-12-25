import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/shell_harness.dart';

/// Usage: a migration throws an error
///
/// The core restored the original database (`LibraryMigrationFailed` with
/// `databaseIntact`); the app opens with that outcome.
Future<void> aMigrationThrowsAnError(WidgetTester tester) => pumpGolpoApp(
  tester,
  database: libraryDatabaseProvider.overrideWith(
    (_) async => throw const LibraryOpenException(
      LibraryMigrationFailed(
        reason: LibraryMigrationFailure.stepFailed,
        fromVersion: 7,
        toVersion: 8,
        databaseIntact: true,
        failedStep: 'm0008',
      ),
    ),
  ),
);
