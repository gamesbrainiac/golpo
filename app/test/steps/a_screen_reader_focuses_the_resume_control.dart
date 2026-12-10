import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

import '../support/library_checks.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the resume control
///
/// Turns the semantics tree on and opens the app; the handle is released by
/// the step that checks the control's size.
Future<void> aScreenReaderFocusesTheResumeControl(WidgetTester tester) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureLibraryWithFakeLauncher(tester);
  expect(find.byKey(continueResumeKey), findsOneWidget);
}
