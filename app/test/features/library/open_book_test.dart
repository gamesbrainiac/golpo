import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:golpo_core/library/testing.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/shell_harness.dart';

Future<void> _pump(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
);

void main() {
  testWidgets('tap opens the book through the launcher', (tester) async {
    final dune = await testLibrary.addBook('Dune', percent: 42);
    await _pump(tester);

    await tester.tap(bookRowFinder('Dune'));
    await tester.pumpAndSettle();

    expect(testLauncher.calls, [(BookLauncherCallKind.open, dune.id)]);
    expect(find.byKey(missingFileDialogKey), findsNothing);
  });

  testWidgets('a missing file shows the recovery and does not open', (
    tester,
  ) async {
    await testLibrary.addBook('Dune');
    testPlayer.missingFiles.add('a.mp3');
    await _pump(tester);

    await tester.tap(bookRowFinder('Dune'));
    await tester.pumpAndSettle();

    expect(find.byKey(missingFileDialogKey), findsOneWidget);
    expect(find.byKey(missingFileCancelKey), findsOneWidget);
    expect(testLauncher.calls, isEmpty);

    await tester.tap(find.byKey(missingFileCancelKey));
    await tester.pumpAndSettle();
    expect(find.byKey(missingFileDialogKey), findsNothing);
  });

  testWidgets('the scan flags the row without a tap', (tester) async {
    await testLibrary.addBook('Dune');
    testPlayer.missingFiles.add('a.mp3');
    await _pump(tester);

    final row = tester.widget<BookRow>(bookRowFinder('Dune'));
    expect(row.availability?.status, AvailabilityStatus.missing);
    expect(
      find.descendant(
        of: bookRowFinder('Dune'),
        matching: find.text('File missing'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(bookRowFinder('Dune')).label,
      contains('file missing'),
    );
  });

  testWidgets('a file that came back opens without a rescan', (tester) async {
    final dune = await testLibrary.addBook('Dune');
    testPlayer.missingFiles.add('a.mp3');
    await _pump(tester);
    testPlayer.missingFiles.clear();

    await tester.tap(bookRowFinder('Dune'));
    await tester.pumpAndSettle();

    expect(testLauncher.opened, [dune.id]);
  });

  testWidgets('a launcher that finds the files missing shows the recovery', (
    tester,
  ) async {
    final dune = await testLibrary.addBook('Dune');
    testLauncher.results[dune.id] = BookLaunchResult.missingFiles;
    await _pump(tester);

    await tester.tap(bookRowFinder('Dune'));
    await tester.pumpAndSettle();

    expect(testLauncher.opened, [dune.id]);
    expect(find.byKey(missingFileDialogKey), findsOneWidget);
  });
}
