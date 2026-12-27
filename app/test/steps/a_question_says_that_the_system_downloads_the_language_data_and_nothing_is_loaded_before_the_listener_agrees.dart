import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

import '../support/listening_harness.dart';

/// Usage: a question says that the system downloads the language data, and nothing is loaded before the listener agrees
Future<void>
aQuestionSaysThatTheSystemDownloadsTheLanguageDataAndNothingIsLoadedBeforeTheListenerAgrees(
  WidgetTester tester,
) async {
  final question = listeningStatusText(tester)!;
  expect(question, contains('iOS has to download language data from Apple'));
  expect(question, contains('Other apps on this device share it'));
  expect(question, contains('English'));
  expect(find.byKey(listeningDownloadYesKey), findsOneWidget);
  expect(find.byKey(listeningDownloadNoKey), findsOneWidget);
  expect(testRecogniser.prepared, isEmpty);
  expect(listeningSwitchIsOn(tester), isFalse);
  // Agreeing loads it, and only then the switch is on.
  await tester.tap(find.byKey(listeningDownloadYesKey));
  await tester.pumpAndSettle();
  expect(testRecogniser.prepared, ['en-US']);
  expect(listeningSwitchIsOn(tester), isTrue);
}
