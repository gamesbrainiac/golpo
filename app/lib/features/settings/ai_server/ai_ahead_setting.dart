/// "Prepare while charging" (add-book-summaries design D11): off until the user
/// turns it on, kept in the library database and in no backup.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// Where the switch is kept.
final aiAheadStoreProvider = FutureProvider<SettingsStore>(
  (ref) async =>
      DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
);

/// Whether it is on; now and after each change.
final aiAheadProvider = StreamProvider<bool>((ref) async* {
  final store = await ref.watch(aiAheadStoreProvider.future);
  yield* store
      .watchString(summariesAheadSettingKey)
      .map((value) => value == 'true')
      .distinct();
});
