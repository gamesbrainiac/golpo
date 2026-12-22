import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The reader's appearance settings on the library settings store.
///
/// Global: every book's Text tab reads the same four rows.
final readerAppearanceSettingsProvider =
    FutureProvider<ReaderAppearanceSettings>((ref) async {
      final db = await ref.watch(libraryDatabaseProvider.future);
      return ReaderAppearanceSettings(DriftSettingsStore(db));
    });

/// The current [ReaderAppearance], live: the reader rebuilds on every change.
/// Defaults until the store has answered.
final readerAppearanceProvider = StreamProvider<ReaderAppearance>((ref) async* {
  final settings = await ref.watch(readerAppearanceSettingsProvider.future);
  yield* settings.watch();
});
