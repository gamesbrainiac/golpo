import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: the app opens
///
/// During a scripted import this brings the app back from the background.
/// The share-sheet scenario that also uses it is not implemented yet.
Future<void> theAppOpens(WidgetTester tester) async {
  if (bddBatch != null) {
    importRig().lifecycle.go(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 500));
    return;
  }
  throw UnimplementedError('the app opens');
}
