import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_strings.dart';

/// Usage: the sheet explains that a text needs an audiobook to link to
Future<void> theSheetExplainsThatATextNeedsAnAudiobookToLinkTo(
  WidgetTester tester,
) async {
  expect(find.byKey(chooseAudiobookEmptyKey), findsOneWidget);
  expect(find.text(ChooseAudiobookStrings.emptyBody), findsOneWidget);
}
