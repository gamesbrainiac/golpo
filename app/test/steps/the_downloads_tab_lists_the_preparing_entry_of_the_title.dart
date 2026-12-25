import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the Downloads tab lists the preparing entry of the title
Future<void> theDownloadsTabListsThePreparingEntryOfTheTitle(
  WidgetTester tester,
) async {
  await showDownloadsTab(tester);
  expect(inDownloads(find.text('Dracula')), findsOneWidget);
  expect(inDownloads(find.text('Preparing download')), findsOneWidget);
}
