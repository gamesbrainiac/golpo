import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user changes the query text to {'stoker'}
Future<void> theUserChangesTheQueryTextTo(WidgetTester tester, String param1) =>
    typeQuery(tester, param1);
