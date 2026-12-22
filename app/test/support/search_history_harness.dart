// Search history for widget tests (add-search-and-downloads task 1.17): the
// store over the running test's in-memory library, the same one the app uses.
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

import 'library_harness.dart';

/// The recent-search store over the test library.
Future<SearchHistoryStore> searchHistoryStore() async {
  final library = testLibrary;
  await library.ready;
  return DriftSearchHistoryStore(
    library.db,
    settings: DriftSettingsStore(library.db),
    clock: FakeClock(),
  );
}

/// Records [queries] in order (the last one is the most recent).
Future<void> seedSearchHistory(List<String> queries) async {
  final store = await searchHistoryStore();
  for (final query in queries) {
    await store.record(query);
  }
}
