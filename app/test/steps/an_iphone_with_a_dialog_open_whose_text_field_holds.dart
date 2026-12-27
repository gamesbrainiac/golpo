import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/shell/keyboard_dismissal.dart';

import '../support/bookmark_harness.dart';
import '../support/keyboard_harness.dart';
import '../support/shell_harness.dart';

/// Usage: an iPhone with a dialog open whose text field holds {'Notes'}
Future<void> anIphoneWithADialogOpenWhoseTextFieldHolds(
  WidgetTester tester,
  String text,
) async {
  await pumpGolpoApp(
    tester,
    overrides: [keyboardNeedsAWayOutProvider.overrideWithValue(true)],
  );
  final service = await loadBookWithoutBookmarks(tester);
  final bookmark = await addBookmark(
    tester,
    service,
    const Duration(seconds: 10),
  );
  useOnScreenKeyboard(tester);
  await openBookmarkSheet(tester);
  await tester.tap(find.byKey(bookmarkEditKey(bookmark.id)));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(bookmarkNoteFieldKey), text);
  await tester.pumpAndSettle();
  expect(keyboardIsUp(tester), isTrue);
}
