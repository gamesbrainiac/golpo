import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows a result with a long title
Future<void> theSearchTabShowsAResultWithALongTitle(WidgetTester tester) async {
  await showSearchItem(
    tester,
    title:
        'The Complete Annotated Collected Works of an Extraordinarily '
        'Prolific Author, Volume One: Early Poems, Letters, Essays and '
        'Other Writings Gathered From Many Archives Across the World',
    narrators: const ['Alan Smith'],
    durationSeconds: 41400,
  );
}
