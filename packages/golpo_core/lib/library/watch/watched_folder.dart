/// Ports of the watched-folder watcher (add-library task 2.14): what a folder
/// offers, and the limits the watcher works within.
///
/// The watched folder is the app Documents folder on iOS and a folder the
/// user chose with the system folder picker on Android. Files found there are
/// COPIED into Golpo's storage (owner decision, design L9), never linked.
library;

import '../import/import_models.dart';

/// Settings key of the Android watched folder: the persisted tree URI the
/// user chose in Settings (task 2.18 writes it; unset means none chosen).
const String watchedFolderTreeSettingKey = 'library.watchedFolderTreeUri';

/// How often the watcher looks and how long a file must stay unchanged
/// (design: thresholds may be tuned without changing the specs).
final class WatchedFolderLimits {
  const WatchedFolderLimits({
    this.pollInterval = const Duration(seconds: 2),
    this.stabilityWindow = const Duration(seconds: 2),
  });

  /// Time between two scans while the app is in the foreground. With the
  /// default window a file is imported at most `window + 2 * interval`
  /// (4 s) after it appears, inside the spec's "within 5 seconds".
  final Duration pollInterval;

  /// A file is imported only once its size and modified time were the same
  /// at two scans at least this far apart.
  final Duration stabilityWindow;
}

/// One file in the watched folder, as a listing reports it.
final class WatchedFile {
  const WatchedFile({
    required this.name,
    required this.location,
    required this.sizeBytes,
    this.modifiedAtMs,
  });

  /// Display name, with its extension.
  final String name;

  /// Opaque identity inside the folder (a path or a document URI).
  final String location;

  final int sizeBytes;

  /// Modified time in milliseconds since the epoch, when the folder knows it.
  final int? modifiedAtMs;

  @override
  String toString() => 'WatchedFile($name, $sizeBytes)';
}

/// Why a folder could not be listed.
enum WatchedFolderErrorKind {
  /// The folder was deleted, moved or is not mounted.
  gone,

  /// The user removed Golpo's access to the folder.
  accessRevoked,

  /// Anything else.
  other,
}

/// A failed folder listing.
final class WatchedFolderException implements Exception {
  const WatchedFolderException(this.kind, [this.message = '']);

  final WatchedFolderErrorKind kind;
  final String message;

  @override
  String toString() => 'WatchedFolderException(${kind.name}): $message';
}

/// A folder the watcher looks at. Listing is cheap (names, sizes and times
/// only); it never reads file contents.
abstract interface class WatchedFolderSource {
  /// The files directly inside the folder. Throws [WatchedFolderException]
  /// when the folder cannot be listed.
  Future<List<WatchedFile>> list();

  /// The import request that COPIES [file] into Golpo's storage.
  ImportRequest requestFor(WatchedFile file);

  /// Removes [file] after it was copied. Returns false when the source
  /// cannot be removed (Android tree access has no delete call); the watcher
  /// then relies on the content hash to avoid importing it again.
  Future<bool> removeSource(WatchedFile file);
}
