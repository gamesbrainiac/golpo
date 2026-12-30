import 'package:flutter_test/flutter_test.dart';

import '../support/recap_harness.dart';

/// Usage: a book has no attached text
Future<void> aBookHasNoAttachedText(WidgetTester tester) async {
  await openRecapPlayer(tester, text: false);
  await openRecapTab(tester);
}
