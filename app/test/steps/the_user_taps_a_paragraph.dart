import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: the user taps a paragraph
Future<void> theUserTapsAParagraph(WidgetTester tester) async {
  final db = await linkedLibrary(tester);
  final f = await openFollow(tester, estimates: true, db: db);
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
  // One of the paragraphs on screen, below the estimated one.
  await tester.tap(
    find.textContaining('C0P${f.estimatedBlock + 2} ', findRichText: true),
  );
  await settleWithDb(tester, f);
}
