import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';

import '../support/choose_audiobook_harness.dart';
import '../support/search_harness.dart';

/// Usage: the user taps the text result {'Dracula'} and links it to {'Dracula'}
Future<void> theUserTapsTheTextResultAndLinksItTo(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await tester.tap(searchRowFinder(param1));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(chooseAudiobookRowKey(chooseScenario.ids[param2]!)),
  );
  await tester.pumpAndSettle();
}
