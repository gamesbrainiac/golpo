import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';

import '../support/follow_harness.dart';

/// Usage: the action is not shown
Future<void> theActionIsNotShown(WidgetTester tester) async {
  expect(followScenario, isNotNull);
  expect(find.byKey(listenFromChapterKey), findsNothing);
}
