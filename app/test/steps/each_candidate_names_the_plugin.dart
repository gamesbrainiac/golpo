import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/candidate_harness.dart';

/// Usage: each candidate names the plugin {'Open Library'}
Future<void> eachCandidateNamesThePlugin(
  WidgetTester tester,
  String pluginName,
) async {
  for (final c in threeKeptCandidates(pluginName)) {
    expect(
      find.descendant(
        of: find.byKey(candidateKey(c.key)),
        matching: find.textContaining(pluginName),
      ),
      findsOneWidget,
      reason: '${c.title} names $pluginName',
    );
  }
}
