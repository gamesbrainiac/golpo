import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/candidate_harness.dart';

/// Usage: the user chooses the candidate {'Dracula'} by {'Bram Stoker'}
Future<void> theUserChoosesTheCandidateBy(
  WidgetTester tester,
  String title,
  String author,
) async {
  final candidate = threeKeptCandidates('Open Library')
      .firstWhere((c) => c.title == title && c.authorLine == author);
  await tester.tap(find.byKey(candidateKey(candidate.key)));
  await tester.pumpAndSettle();
}
