import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the preparing entry shows {'Sent to Premiumize. Preparing: 42%'}
Future<void> thePreparingEntryShows(WidgetTester tester, String param1) async {
  expect(inDownloads(find.text(param1)), findsOneWidget);
}
