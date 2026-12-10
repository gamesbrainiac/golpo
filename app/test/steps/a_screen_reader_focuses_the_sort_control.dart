import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';

import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the sort control
///
/// Turns the semantics tree on and opens the app; the handle is released by
/// the step that checks the control's size.
Future<void> aScreenReaderFocusesTheSortControl(WidgetTester tester) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
  expect(find.byKey(librarySortButtonKey), findsOneWidget);
}
