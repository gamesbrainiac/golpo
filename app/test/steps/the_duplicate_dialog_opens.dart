import 'package:flutter_test/flutter_test.dart';

import '../support/landscape_harness.dart';

/// Usage: the duplicate dialog opens
///
/// On the current window and text scale: an import finds a duplicate with long
/// titles and asks.
Future<void> theDuplicateDialogOpens(WidgetTester tester) =>
    openDuplicateDialog(tester);
