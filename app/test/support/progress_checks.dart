import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import 'delete_checks.dart';
import 'library_harness.dart';

export 'package:golpo/features/library/progress_actions.dart'
    show
        progressFailureKey,
        resetCancelKey,
        resetConfirmKey,
        resetConfirmationKey;

/// Pumps the app with the fake player unless a step already did.
Future<void> ensureLibraryForProgress(WidgetTester tester) =>
    ensureLibraryForDelete(tester);

/// Opens the actions menu of the row titled [title] and chooses an entry.
Future<void> chooseRowAction(
  WidgetTester tester,
  String title,
  Key entry,
) async {
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(entry));
  await tester.pumpAndSettle();
}

/// Chooses "Reset progress" for [title], which opens the confirmation.
Future<void> chooseResetProgress(WidgetTester tester, String title) =>
    chooseRowAction(tester, title, rowResetKey);

/// The progress of the book titled [title] as stored.
Future<BookProgressSnapshot> storedProgress(String title) async {
  final p = await testLibrary.progress.getProgress(testLibrary.bookIds[title]!);
  return (position: p!.positionMs, finished: p.finished);
}

typedef BookProgressSnapshot = ({int position, bool finished});
