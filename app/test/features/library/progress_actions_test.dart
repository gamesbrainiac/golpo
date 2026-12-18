import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/progress_checks.dart';

Finder _text(String title, String text) =>
    find.descendant(of: bookRowFinder(title), matching: find.text(text));

void main() {
  group('reset progress', () {
    testWidgets('the confirmation names the book and keeps bookmarks', (
      tester,
    ) async {
      await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);
      await chooseResetProgress(tester, 'Dune');

      expect(find.byKey(resetConfirmationKey), findsOneWidget);
      expect(find.text('Reset progress of "Dune"?'), findsOneWidget);
      expect(find.textContaining('bookmarks are kept'), findsOneWidget);
      final cancel = tester.widget<TextButton>(find.byKey(resetCancelKey));
      expect(cancel.autofocus, isTrue);
      expect(
        tester.getSemantics(find.byKey(resetConfirmKey)),
        matchesSemantics(
          label: 'Reset progress of "Dune" to the start',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      for (final key in [resetCancelKey, resetConfirmKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
        );
      }
      expect((await storedProgress('Dune')).position, isNonZero);
    });

    testWidgets('confirming resets the position and the row', (tester) async {
      await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);
      expect(_text('Dune', '42%'), findsOneWidget);

      await chooseResetProgress(tester, 'Dune');
      await tester.tap(find.byKey(resetConfirmKey));
      await tester.pumpAndSettle();

      expect(_text('Dune', 'New'), findsOneWidget);
      expect((await storedProgress('Dune')).position, 0);
    });

    testWidgets('cancelling changes nothing', (tester) async {
      await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);
      await chooseResetProgress(tester, 'Dune');
      await tester.tap(find.byKey(resetCancelKey));
      await tester.pumpAndSettle();

      expect(find.byKey(resetConfirmationKey), findsNothing);
      expect(_text('Dune', '42%'), findsOneWidget);
    });

    testWidgets('the menu entry is labelled and 44 points high', (
      tester,
    ) async {
      await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);
      await tester.tap(find.byTooltip('Actions for Dune'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Reset progress of Dune'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(rowResetKey)).height,
        greaterThanOrEqualTo(44),
      );
    });

    testWidgets('a finished book offers Mark unfinished, not Mark finished', (
      tester,
    ) async {
      await testLibrary.addBook('Dune', percent: 42, finished: true);
      await ensureLibraryForProgress(tester);
      await tester.tap(find.byTooltip('Actions for Dune'));
      await tester.pumpAndSettle();
      expect(find.byKey(rowMarkFinishedKey), findsNothing);
      expect(find.byKey(rowMarkUnfinishedKey), findsOneWidget);
    });
  });

  group('a loaded book', () {
    testWidgets('is unloaded before the reset so a save cannot undo it', (
      tester,
    ) async {
      final dune = await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);
      await chooseResetProgress(tester, 'Dune');
      await tester.tap(find.byKey(resetConfirmKey));
      await tester.pumpAndSettle();
      expect(testLauncher.unloaded, [dune.id]);
    });
  });

  group('mark finished and unfinished', () {
    testWidgets('marking finished shows Done and unfinishing restores', (
      tester,
    ) async {
      await testLibrary.addBook('Dune', percent: 42);
      await ensureLibraryForProgress(tester);

      await chooseRowAction(tester, 'Dune', rowMarkFinishedKey);
      expect(_text('Dune', 'Done'), findsOneWidget);
      expect((await storedProgress('Dune')).finished, isTrue);

      await chooseRowAction(tester, 'Dune', rowMarkUnfinishedKey);
      expect(_text('Dune', '42%'), findsOneWidget);
    });
  });
}
