// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden test/features/library/recovery_screens_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_folder_screen.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/recovery/library_open_problem.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _newer = LibraryNewerSchema(foundVersion: 9, supportedVersion: 8);
const _failed = LibraryMigrationFailed(
  reason: LibraryMigrationFailure.stepFailed,
  fromVersion: 7,
  toVersion: 8,
  databaseIntact: true,
);

Override _failing(LibraryOpenOutcome outcome) => libraryDatabaseProvider
    .overrideWith((_) async => throw LibraryOpenException(outcome));

void main() {
  setUpAll(loadGolpoFonts);

  group('newer version', () {
    testWidgets('says what happened, what to do and that nothing changed', (
      tester,
    ) async {
      await pumpGolpoApp(tester, database: _failing(_newer));
      expect(find.byKey(libraryNewerVersionKey), findsOneWidget);
      expect(find.text('This library needs a newer Golpo'), findsOneWidget);
      expect(
        find.text(
          'This library was saved by a newer version of Golpo, so this '
          'version cannot open it. Update Golpo, then open it again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing has been changed'), findsOneWidget);
      expect(find.byKey(libraryRecoveryKey), findsNothing);
      expectNoLibraryMutations();
      // Edition-neutral: no store and no release channel is named.
      for (final word in ['Play', 'Store', 'GitHub', 'releases', 'F-Droid']) {
        expect(find.textContaining(word), findsNothing, reason: word);
      }
    });

    testWidgets('has a heading and a labelled, 48 point action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGolpoApp(tester, database: _failing(_newer));
      expect(
        tester.getSemantics(find.text('This library needs a newer Golpo')),
        isSemantics(label: 'This library needs a newer Golpo', isHeader: true),
      );
      expect(find.bySemanticsLabel('Try again'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(libraryOpenRetryKey)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });

    testWidgets('try again opens the library once it can be opened', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      var attempts = 0;
      await pumpGolpoApp(
        tester,
        database: libraryDatabaseProvider.overrideWith((_) async {
          if (++attempts == 1) throw const LibraryOpenException(_newer);
          return testLibrary.db;
        }),
      );
      expect(find.byKey(libraryNewerVersionKey), findsOneWidget);
      await tester.tap(find.byKey(libraryOpenRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(libraryNewerVersionKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
    });
  });

  group('recovery', () {
    testWidgets('a failed migration says the original was put back', (
      tester,
    ) async {
      await pumpGolpoApp(tester, database: _failing(_failed));
      expect(find.byKey(libraryRecoveryKey), findsOneWidget);
      expect(find.byKey(libraryRecoveryBannerKey), findsOneWidget);
      expect(
        find.text('Your library could not be opened normally'),
        findsOneWidget,
      );
      expect(find.textContaining('put back exactly as it was'), findsOneWidget);
      expect(find.text(libraryRecoveryDisabled), findsOneWidget);
      expect(find.byKey(libraryNewerVersionKey), findsNothing);
      expectNoLibraryMutations();
    });

    testWidgets('the reason follows the outcome', (tester) async {
      expect(
        libraryRecoveryReason(const LibraryCorrupt()),
        contains('could not be read'),
      );
      expect(
        libraryRecoveryReason(
          const LibraryMigrationFailed(
            reason: LibraryMigrationFailure.insufficientStorage,
            fromVersion: 7,
            toVersion: 8,
            databaseIntact: true,
          ),
        ),
        contains('free space'),
      );
      expect(
        libraryRecoveryReason(
          const LibraryMigrationFailed(
            reason: LibraryMigrationFailure.backupMissing,
            fromVersion: 7,
            toVersion: 8,
            databaseIntact: false,
          ),
        ),
        contains('left exactly as found'),
      );
    });

    testWidgets('a corrupt file shows the recovery screen', (tester) async {
      await pumpGolpoApp(tester, database: _failing(const LibraryCorrupt()));
      expect(find.byKey(libraryRecoveryKey), findsOneWidget);
      expect(find.textContaining('could not be read'), findsOneWidget);
    });

    testWidgets('the banner is a heading and a live region, once', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGolpoApp(tester, database: _failing(_failed));
      final node = tester.getSemantics(find.byKey(libraryRecoveryBannerKey));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      expect(
        find.bySemanticsLabel(RegExp('could not be opened normally')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a folder shows the same screen and still goes back', (
      tester,
    ) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await pumpGolpoApp(
        tester,
        database: _failing(_failed),
        location: libraryFolderLocation(folder.id),
      );
      expect(find.byKey(libraryRecoveryKey), findsOneWidget);
      expect(find.byKey(libraryBackKey), findsOneWidget);
      expectNoLibraryMutations();
    });

    testWidgets('nothing writes: the database is never reached', (
      tester,
    ) async {
      var opened = 0;
      await pumpGolpoApp(
        tester,
        database: libraryDatabaseProvider.overrideWith((_) async {
          opened++;
          throw const LibraryOpenException(_failed);
        }),
      );
      expect(opened, 1);
      expect(find.byKey(libraryRecoveryKey), findsOneWidget);
    });
  });

  for (final (name, outcome) in [
    ('newer', _newer as LibraryOpenOutcome),
    ('recovery', _failed),
  ]) {
    testWidgets('$name holds at 200% text on a 320 point phone', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: 2, size: const Size(320, 640));
      await pumpGolpoApp(tester, database: _failing(outcome));
      await tester.ensureVisible(find.byKey(libraryOpenRetryKey));
      await tester.pump();
      expect(find.byKey(libraryOpenRetryKey).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'layout overflow');
    });

    testWidgets('$name holds at 200% text on a landscape tablet', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true, textScale: 2);
      await pumpGolpoApp(tester, database: _failing(outcome));
      expect(find.byKey(libraryOpenRetryKey), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'layout overflow');
    });

    testWidgets('$name in landscape on a phone scrolls to its action', (
      tester,
    ) async {
      useDevice(tester, phone, landscape: true, textScale: 2);
      await pumpGolpoApp(tester, database: _failing(outcome));
      await tester.ensureVisible(find.byKey(libraryOpenRetryKey));
      expect(tester.takeException(), isNull, reason: 'layout overflow');
    });

    for (final dark in [false, true]) {
      testWidgets(
        '$name golden ${dark ? 'dark' : 'light'}',
        tags: ['golden'],
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          await pumpGolpoApp(tester, database: _failing(outcome));
          await expectLater(
            find.byType(Scaffold).first,
            matchesGoldenFile(
              'goldens/library_${name}_${dark ? 'dark' : 'light'}.png',
            ),
          );
        },
      );
    }
  }
}
