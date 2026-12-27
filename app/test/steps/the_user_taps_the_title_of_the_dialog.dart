import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_text.dart';

/// Usage: the user taps the title of the dialog
Future<void> theUserTapsTheTitleOfTheDialog(WidgetTester tester) async {
  await tester.tap(find.text(bookmarkEditTitle), warnIfMissed: false);
  await tester.pumpAndSettle();
}
