/// Which books of a library level are listed, by listening status, and where
/// the choice is remembered.
library;

import 'settings_store.dart';

/// The listening status the Library tab filters by.
///
/// A filter keeps the books whose status matches and always keeps folders,
/// so the user can still navigate into them. It applies to the browsed level
/// only; search looks across the whole library and ignores it.
///
/// Status is read from the stored progress: a finished book is the one whose
/// finished flag is set; a started book has a saved position above zero and is
/// not finished; a book with no progress row, or a position of zero, has not
/// been started.
enum LibraryStatusFilter {
  /// No filtering.
  all,

  /// Progress above 0% and below 100%: started and not finished.
  inProgress,

  /// No listening progress.
  notStarted,

  /// Marked finished (100%).
  finished;

  /// The filter stored as [name], or null for an unknown value.
  static LibraryStatusFilter? parse(String? name) {
    for (final filter in values) {
      if (filter.name == name) return filter;
    }
    return null;
  }
}

/// The filter used until the user picks one.
const defaultLibraryFilter = LibraryStatusFilter.all;

/// The settings key holding the chosen [LibraryStatusFilter].
const libraryFilterSettingKey = 'library.filter';

/// Typed access to the chosen [LibraryStatusFilter] in a [SettingsStore].
final class LibraryFilterPreference {
  /// Creates the accessor over [_store].
  const LibraryFilterPreference(this._store);

  final SettingsStore _store;

  /// The stored choice, or [defaultLibraryFilter] when none is stored or the
  /// stored text is not a known filter.
  Future<LibraryStatusFilter> read() async =>
      _decode(await _store.getString(libraryFilterSettingKey));

  /// Stores [filter].
  Future<void> write(LibraryStatusFilter filter) =>
      _store.setString(libraryFilterSettingKey, filter.name);

  /// Emits the choice now and after each change.
  Stream<LibraryStatusFilter> watch() =>
      _store.watchString(libraryFilterSettingKey).map(_decode);

  static LibraryStatusFilter _decode(String? raw) =>
      LibraryStatusFilter.parse(raw) ?? defaultLibraryFilter;
}
