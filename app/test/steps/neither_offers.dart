import 'package:flutter_test/flutter_test.dart';

import 'the_page_of_each_is_opened.dart';

/// Usage: neither offers {'Allow any website'}
Future<void> neitherOffers(WidgetTester tester, String param1) async {
  expect(pagesWithAnyWebsiteSwitch, 0);
  expect(find.text(param1, skipOffstage: false), findsNothing);
}
