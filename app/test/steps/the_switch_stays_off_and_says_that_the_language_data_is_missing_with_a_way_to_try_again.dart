import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

import '../support/listening_harness.dart';

/// Usage: the switch stays off and says that the language data is missing, with a way to try again
Future<void>
theSwitchStaysOffAndSaysThatTheLanguageDataIsMissingWithAWayToTryAgain(
  WidgetTester tester,
) async {
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(listeningStatusText(tester), contains('language data'));
  expect(listeningStatusText(tester), contains('missing'));
  expect(testRecogniser.prepared, isEmpty);
  expect(find.byKey(listeningTryAgainKey), findsOneWidget);
}
