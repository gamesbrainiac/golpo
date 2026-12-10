import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps the row of {'Dune'}
///
/// Pumps the app (if no step did) with the fake launcher as the player, so
/// the scenario sees what the library asks of playback.
Future<void> theUserTapsTheRowOf(WidgetTester tester, String param1) async {
  if (!golpoAppPumped) {
    await pumpGolpoApp(
      tester,
      overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
    );
  }
  await tester.tap(bookRowFinder(param1));
  await tester.pumpAndSettle();
}
