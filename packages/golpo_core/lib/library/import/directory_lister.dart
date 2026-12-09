/// Directory listing with entry kinds, for folder imports.
library;

import 'import_file_system.dart';

/// What a directory entry is. Symbolic links are reported as such, never
/// resolved: a folder import must not leave the folder it was given.
enum DirectoryEntryKind { file, directory, symlink, other }

/// One entry of a directory listing.
final class DirectoryEntry {
  const DirectoryEntry({
    required this.name,
    required this.kind,
    this.sizeBytes = 0,
  });

  /// Base name.
  final String name;

  /// File, directory, link or something else (socket, device).
  final DirectoryEntryKind kind;

  /// Size in bytes of a file; 0 otherwise.
  final int sizeBytes;

  @override
  String toString() => 'DirectoryEntry($name, ${kind.name}, $sizeBytes)';
}

/// Lists directories without following links. Kept apart from
/// [ImportFileSystem] so the copy and metadata code does not depend on it;
/// the `dart:io` file system implements both.
abstract interface class DirectoryLister {
  /// The entries directly inside directory [path] (no order is promised).
  /// Throws [ImportIoException] with [ImportIoErrorKind.notFound] when
  /// [path] is not a directory.
  Future<List<DirectoryEntry>> listEntries(String path);
}
