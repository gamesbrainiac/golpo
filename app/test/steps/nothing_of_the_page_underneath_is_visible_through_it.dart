import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_slide_checks.dart';

/// Usage: nothing of the page underneath is visible through it
Future<void> nothingOfThePageUnderneathIsVisibleThroughIt(
  WidgetTester tester,
) async {
  try {
    await expectOldPageCovered(tester);
    await tester.pumpAndSettle();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}
