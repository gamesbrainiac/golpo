import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';

/// Usage: all destinations remain reachable
Future<void> allDestinationsRemainReachable(WidgetTester tester) =>
    expectAllDestinationsReachable(tester);
