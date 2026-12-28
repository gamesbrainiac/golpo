import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app is opened on the Library tab
Future<void> theAppIsOpenedOnTheLibraryTab(WidgetTester tester) =>
    pumpGolpoApp(tester);
