import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/shell_harness.dart';

/// Usage: the database is from a newer app version
Future<void> theDatabaseIsFromANewerAppVersion(WidgetTester tester) =>
    pumpGolpoApp(
      tester,
      database: libraryDatabaseProvider.overrideWith(
        (_) async => throw const LibraryOpenException(
          LibraryNewerSchema(foundVersion: 9, supportedVersion: 8),
        ),
      ),
    );
