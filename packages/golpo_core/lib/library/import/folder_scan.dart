/// Reads a directory tree through [DirectoryLister] into a [ScannedFolder].
library;

import 'directory_lister.dart';
import 'folder_plan.dart';
import 'import_file_system.dart';

/// Scans the directory [path] and everything below it, never following
/// symbolic links (they appear as [ScannedFile.isSymlink] entries).
///
/// Stops with [FolderScanException] as soon as the tree is deeper than
/// [limits.maxDepth] or has more than [limits.maxEntries] entries, so a huge
/// folder is not read to the end first.
Future<ScannedFolder> scanFolder(
  DirectoryLister lister,
  String path, {
  FolderImportLimits limits = const FolderImportLimits(),
  bool Function()? isCancelled,
}) async {
  var seen = 0;

  Future<ScannedFolder> scan(String dir, String name, int depth) async {
    if (depth > limits.maxDepth) {
      throw FolderScanException(
        FolderScanErrorKind.tooDeep,
        'The folder is nested deeper than ${limits.maxDepth} levels.',
        path: dir,
      );
    }
    final List<DirectoryEntry> entries;
    try {
      entries = await lister.listEntries(dir);
    } on ImportIoException catch (e) {
      throw FolderScanException(
        switch (e.kind) {
          ImportIoErrorKind.notFound => FolderScanErrorKind.notAFolder,
          ImportIoErrorKind.limitExceeded => FolderScanErrorKind.tooManyEntries,
          _ => FolderScanErrorKind.unreadable,
        },
        e.message,
        path: dir,
      );
    }
    seen += entries.length;
    if (seen > limits.maxEntries) {
      throw FolderScanException(
        FolderScanErrorKind.tooManyEntries,
        'The folder holds more than ${limits.maxEntries} entries.',
        path: dir,
      );
    }
    final files = <ScannedFile>[];
    final folders = <ScannedFolder>[];
    for (final entry in entries) {
      if (isCancelled?.call() ?? false) break;
      final child = _join(dir, entry.name);
      switch (entry.kind) {
        case DirectoryEntryKind.directory:
          // Hidden and system directories are not entered at all.
          if (_isNoise(entry.name)) {
            folders.add(ScannedFolder(name: entry.name, path: child));
          } else {
            folders.add(await scan(child, entry.name, depth + 1));
          }
        case DirectoryEntryKind.file:
          files.add(
            ScannedFile(
              name: entry.name,
              path: child,
              sizeBytes: entry.sizeBytes,
            ),
          );
        case DirectoryEntryKind.symlink:
          files.add(
            ScannedFile(
              name: entry.name,
              path: child,
              sizeBytes: 0,
              isSymlink: true,
            ),
          );
        case DirectoryEntryKind.other:
          files.add(
            ScannedFile(
              name: entry.name,
              path: child,
              sizeBytes: 0,
              isOther: true,
            ),
          );
      }
    }
    return ScannedFolder(name: name, path: dir, files: files, folders: folders);
  }

  return scan(path, _baseName(path), 0);
}

bool _isNoise(String name) {
  final lower = name.toLowerCase();
  return name.startsWith('.') ||
      lower == '__macosx' ||
      lower == r'$recycle.bin' ||
      lower == 'system volume information';
}

String _join(String dir, String name) =>
    dir.endsWith('/') || dir.endsWith(r'\') ? '$dir$name' : '$dir/$name';

String _baseName(String path) {
  var end = path.length;
  while (end > 1 && (path[end - 1] == '/' || path[end - 1] == r'\')) {
    end--;
  }
  final trimmed = path.substring(0, end);
  final i = trimmed.lastIndexOf(RegExp(r'[/\\]'));
  final name = i < 0 ? trimmed : trimmed.substring(i + 1);
  return name.isEmpty ? 'Folder' : name;
}
