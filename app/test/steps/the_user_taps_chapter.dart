import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user taps chapter {7}
Future<void> theUserTapsChapter(WidgetTester tester, num number) async {
  final row = find.byKey(chapterRowKey(number.toInt() - 1));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.descendant(
      of: find.byKey(chapterListKey),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.tap(row);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
