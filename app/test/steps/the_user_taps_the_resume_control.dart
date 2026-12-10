import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

import '../support/library_checks.dart';

/// Usage: the user taps the resume control
Future<void> theUserTapsTheResumeControl(WidgetTester tester) async {
  await ensureLibraryWithFakeLauncher(tester);
  await tester.tap(find.byKey(continueResumeKey));
  await tester.pumpAndSettle();
}
