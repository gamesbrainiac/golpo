import 'package:flutter_test/flutter_test.dart';

import '../support/landscape_harness.dart';

/// Usage: the dialog buttons stay reachable
Future<void> theDialogButtonsStayReachable(WidgetTester tester) async {
  for (final key in duplicateControls) {
    await expectReachable(tester, key, reason: 'duplicate dialog');
  }
}
