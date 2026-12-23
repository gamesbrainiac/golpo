import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';

import '../support/follow_harness.dart';

/// Usage: the action is not shown and a note says {'No matching audio chapter'}
Future<void> theActionIsNotShownAndANoteSays(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(listenFromChapterKey), findsNothing);
  expect(followScenario.noAudioNote(tester), param1);
}
