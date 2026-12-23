import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';

import '../support/auto_scroll_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: the user taps it and chooses {'Listen from about here'}
///
/// "It" is the paragraph the reader shows (the last one named by the Given:
/// paragraph 50 of the audio chapter's text chapter).
Future<void> theUserTapsItAndChooses(WidgetTester tester, String action) async {
  final f = followScenario;
  final chapter = f.audioChapter!;
  await tester.tap(find.textContaining('C${chapter}P49 ', findRichText: true));
  await settleWithDb(tester, f);
  final key = switch (action) {
    listenFromHereLabel => readerListenFromHereKey,
    hearingThisLabel => readerHearingThisKey,
    _ => throw ArgumentError('Unknown paragraph action: $action'),
  };
  await tester.tap(find.byKey(key));
  await settleWithDb(tester, f);
}
