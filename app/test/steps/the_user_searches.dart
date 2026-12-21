import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user searches {'dracula'}
Future<void> theUserSearches(WidgetTester tester, String param1) =>
    typeQuery(tester, param1);
