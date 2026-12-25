import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the user opens the Downloads tab
Future<void> theUserOpensTheDownloadsTab(WidgetTester tester) =>
    showDownloadsTab(tester);
