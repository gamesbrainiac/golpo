import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/candidate_harness.dart';

/// Usage: the candidate sheet lists the three candidates best first
Future<void> theCandidateSheetListsTheThreeCandidatesBestFirst(
  WidgetTester tester,
) async {
  final expected = threeKeptCandidates('Open Library');
  expect(find.byKey(candidateSheetKey), findsOneWidget);
  final tops = [
    for (final c in expected)
      tester.getTopLeft(find.byKey(candidateKey(c.key))).dy,
  ];
  expect(tops, hasLength(3));
  expect(tops[0], lessThan(tops[1]));
  expect(tops[1], lessThan(tops[2]));
  expect(
    find.descendant(
      of: find.byKey(candidateKey(expected.first.key)),
      matching: find.text('Dracula'),
    ),
    findsOneWidget,
  );
}
