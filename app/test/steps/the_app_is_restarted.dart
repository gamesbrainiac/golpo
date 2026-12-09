import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app is restarted
Future<void> theAppIsRestarted(WidgetTester tester) => restartGolpoApp(tester);
