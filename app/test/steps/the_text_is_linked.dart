import 'package:flutter_test/flutter_test.dart';

import '../support/clear_corrections_harness.dart';

/// Usage: the text is linked
///
/// Shows the Companion text card of the linked book (a one-file audiobook
/// without chapters, as the Given said).
Future<void> theTextIsLinked(WidgetTester tester) async {
  await pumpNoChaptersCard(
    tester,
    noChapters: true,
    sets: noChaptersScenario.sets,
  );
}
