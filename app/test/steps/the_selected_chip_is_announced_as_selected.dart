import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: the selected chip is announced as selected
Future<void> theSelectedChipIsAnnouncedAsSelected(WidgetTester tester) async {
  ensureScreenReader(tester);
  await tester.pump();
  for (final id in [null, 'library']) {
    final node = tester.getSemantics(find.byKey(searchChipKey(id)));
    expect(isSelectedNode(node), id == null, reason: 'chip ${id ?? 'All'}');
  }
  releaseScreenReader();
}
