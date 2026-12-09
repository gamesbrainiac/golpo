import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the app is left
///
/// During a scripted import this sends the app to the background (an action).
/// Otherwise it checks that system back left the app (an assertion).
Future<void> theAppIsLeft(WidgetTester tester) async {
  if (bddBatch != null) {
    importRig().lifecycle.go(AppLifecycleState.paused);
    await tester.pump();
    return;
  }
  expect(systemPops, hasLength(1));
}
