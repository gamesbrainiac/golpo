import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';

import '../support/choose_audiobook_harness.dart';

/// Usage: a sheet lists the library audiobooks with {'Dracula'} first
Future<void> aSheetListsTheLibraryAudiobooksWithFirst(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(chooseAudiobookSheetKey), findsOneWidget);
  final first = find.byKey(chooseAudiobookRowKey(chooseScenario.ids[param1]!));
  expect(first, findsOneWidget);
  final top = tester.getTopLeft(first).dy;
  for (final id in chooseScenario.ids.values) {
    final row = find.byKey(chooseAudiobookRowKey(id));
    expect(tester.getTopLeft(row).dy, greaterThanOrEqualTo(top));
  }
}
