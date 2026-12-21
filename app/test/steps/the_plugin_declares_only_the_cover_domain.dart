import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the plugin {'Mock Store'} declares only the cover domain {'covers.example.org'}
Future<void> thePluginDeclaresOnlyTheCoverDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  allowCoverDomains(param1, [param2]);
}
