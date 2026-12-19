/// The iOS Documents folder (or any directory) as a [WatchedFolderSource],
/// listed with `dart:io`.
library;

import 'dart:io';

import '../../import/import_models.dart';
import '../watched_folder.dart';

/// Lists the files directly inside [path] and removes a file once it was
/// copied into Golpo's storage.
final class DirectoryWatchedFolder implements WatchedFolderSource {
  const DirectoryWatchedFolder(this.path);

  final String path;

  @override
  Future<List<WatchedFile>> list() async {
    final dir = Directory(path);
    final List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } on FileSystemException catch (e) {
      throw WatchedFolderException(WatchedFolderErrorKind.gone, e.message);
    }
    final files = <WatchedFile>[];
    for (final entry in entries) {
      if (entry is! File) continue;
      try {
        final stat = await entry.stat();
        files.add(
          WatchedFile(
            name: entry.uri.pathSegments.last,
            location: entry.path,
            sizeBytes: stat.size,
            modifiedAtMs: stat.modified.millisecondsSinceEpoch,
          ),
        );
      } on FileSystemException {
        // Vanished between listing and stat: skipped quietly.
      }
    }
    return files;
  }

  @override
  ImportRequest requestFor(WatchedFile file) =>
      ImportRequest(sourcePaths: [file.location]);

  @override
  Future<bool> removeSource(WatchedFile file) async {
    try {
      await File(file.location).delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
