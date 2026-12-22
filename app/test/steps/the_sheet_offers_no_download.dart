import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_strings.dart';

import '../support/choose_audiobook_harness.dart';

/// Usage: the sheet offers no download
Future<void> theSheetOffersNoDownload(WidgetTester tester) async {
  expect(find.text(ChooseAudiobookStrings.linkAction), findsNothing);
  expect(chooseScenario.link.downloads, isEmpty);
}
