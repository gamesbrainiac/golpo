import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening is on and the language data of a book's language is missing
Future<void> listeningIsOnAndTheLanguageDataOfABooksLanguageIsMissing(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(
    tester,
    support: SpeechSupport.needsDownload,
  );
  await tab.pause(tester);
}
