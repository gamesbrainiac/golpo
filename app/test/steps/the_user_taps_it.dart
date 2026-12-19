import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user taps it
///
/// Taps the bookmark a bookmark scenario prepared (opening the sheet first),
/// or else the mini player.
Future<void> theUserTapsIt(WidgetTester tester) async {
  final bookmark = bookmarkToTap;
  if (bookmark != null) {
    await openBookmarkSheet(tester);
    await tapBookmarkRow(tester, bookmark);
    return;
  }
  await tester.tap(find.byKey(miniPlayerOpenKey));
  await tester.pumpAndSettle();
}
