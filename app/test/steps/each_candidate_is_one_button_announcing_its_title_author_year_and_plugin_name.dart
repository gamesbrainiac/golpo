import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/candidate_harness.dart';

/// Usage: each candidate is one button announcing its title, author, year and plugin name
Future<void> eachCandidateIsOneButtonAnnouncingItsTitleAuthorYearAndPluginName(
  WidgetTester tester,
) async {
  for (final c in threeKeptCandidates('Open Library')) {
    final node = tester.getSemantics(find.byKey(candidateKey(c.key)));
    expect(node.label, candidateSpoken(c));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.label, contains(c.title));
    expect(node.label, contains('Open Library'));
    if (c.authorLine != null) expect(node.label, contains(c.authorLine!));
    if (c.year != null) expect(node.label, contains('${c.year}'));
  }
}
