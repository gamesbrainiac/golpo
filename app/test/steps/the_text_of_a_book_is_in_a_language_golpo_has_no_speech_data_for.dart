import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text of a book is in a language Golpo has no speech data for
Future<void> theTextOfABookIsInALanguageGolpoHasNoSpeechDataFor(
  WidgetTester tester,
) async {
  await openListeningTab(tester, on: false, language: 'da');
}
