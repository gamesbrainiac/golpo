import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the user looks at the entry
Future<void> theUserLooksAtTheEntry(WidgetTester tester) =>
    openDownloadsTab(tester);
