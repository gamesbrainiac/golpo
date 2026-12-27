import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the preparing entry does not offer {'Plugin settings'}
Future<void> thePreparingEntryDoesNotOffer(
  WidgetTester tester,
  String param1,
) async {
  // The only entry of the tab.
  preparingRowId();
  expect(inDownloads(find.text(param1)), findsNothing);
}
