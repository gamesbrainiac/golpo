import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: no request is made to {'other.example.net'}
///
/// Asked of the host's cover download (the only way a cover is fetched): the
/// address was refused before any request, and nothing was requested there.
Future<void> noRequestIsMadeTo(WidgetTester tester, String param1) async {
  final covers = searchScenario.covers;
  expect(covers.requestedHost(param1), isFalse);
  expect(covers.reached.where((u) => u.host == param1), isEmpty);
}
