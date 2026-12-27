import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: {'Find my place'} says that this device does not recognise that language, and no recognition runs
Future<void> saysThatThisDeviceDoesNotRecogniseThatLanguageAndNoRecognitionRuns(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(
    find.text('This device does not recognise the language of this text.'),
    findsOneWidget,
  );
  final tab = listeningTab;
  await tab.tapText(tester, param1);
  expect(tab.recogniser.requests, isEmpty);
}
