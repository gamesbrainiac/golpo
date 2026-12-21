/// Deleting an entry's files from disk (add-search-and-downloads design D9,
/// cancel and retry of task 3.5). The store keeps rows only, so the manager
/// goes through this seam; tests inject a recording one.
library;

import 'dart:io';

/// Deletes downloaded data. Both methods succeed when the target is missing.
abstract interface class DownloadFileRemover {
  /// Deletes the file at [path].
  Future<void> deleteFile(String path);

  /// Deletes the directory at [path] with everything in it.
  Future<void> deleteDirectory(String path);
}

/// [DownloadFileRemover] on the real file system.
final class IoDownloadFileRemover implements DownloadFileRemover {
  const IoDownloadFileRemover();

  @override
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> deleteDirectory(String path) async {
    final dir = Directory(path);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
