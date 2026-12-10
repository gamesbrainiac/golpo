/// How the children of a library level are ordered, and where the choice is
/// remembered.
library;

import 'settings_store.dart';

/// The order the Library tab lists a level in.
///
/// One choice for the whole library (not per folder), kept in the settings
/// store. Every mode except [manual] lists folders first (by title), then the
/// books in the mode's order; [manual] is the stored `sortOrder`, folders and
/// books mixed as the user arranged them.
///
/// Ties are broken the same way in every mode: by normalised title (case and
/// diacritics ignored, see `normalizeTitle`), then by the exact title, then by
/// id, so the order is total and paging never skips or repeats an item.
enum LibrarySort {
  /// Normalised title, A to Z.
  title,

  /// Normalised author, A to Z; books without an author come last. Ties by
  /// title.
  author,

  /// Most recently played first; books never played follow, by title.
  recentlyPlayed,

  /// Most recently added first.
  recentlyAdded,

  /// The user's own order (`sortOrder`).
  manual;

  /// The mode stored as [name], or null for an unknown value.
  static LibrarySort? parse(String? name) {
    for (final mode in values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}

/// The sort used until the user picks one: the stored manual order, which is
/// what the library showed before sorting existed.
const defaultLibrarySort = LibrarySort.manual;

/// The settings key holding the chosen [LibrarySort].
const librarySortSettingKey = 'library.sort';

/// Typed access to the chosen [LibrarySort] in a [SettingsStore].
final class LibrarySortPreference {
  /// Creates the accessor over [_store].
  const LibrarySortPreference(this._store);

  final SettingsStore _store;

  /// The stored choice, or [defaultLibrarySort] when none is stored or the
  /// stored text is not a known mode (for example from a newer version).
  Future<LibrarySort> read() async =>
      _decode(await _store.getString(librarySortSettingKey));

  /// Stores [sort].
  Future<void> write(LibrarySort sort) =>
      _store.setString(librarySortSettingKey, sort.name);

  /// Emits the choice now and after each change.
  Stream<LibrarySort> watch() =>
      _store.watchString(librarySortSettingKey).map(_decode);

  static LibrarySort _decode(String? raw) =>
      LibrarySort.parse(raw) ?? defaultLibrarySort;
}
