import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the language data for the text is missing
Future<void> theLanguageDataForTheTextIsMissing(WidgetTester tester) async {
  final tab = await openListeningTab(
    tester,
    support: SpeechSupport.needsDownload,
  );
  await tab.tap(tester, findMyPlaceKey);
}
