import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the Downloads tab lists no entry for the title
Future<void> theDownloadsTabListsNoEntryForTheTitle(WidgetTester tester) async {
  expect(preparingWorld.queue.queue, isEmpty);
  expect(inDownloads(find.text('Dracula')), findsNothing);
}
