/// Guarded deletion of downloaded data and the start-up orphan sweep
/// (add-search-and-downloads spec "Partial data cleanup", task 3.12).
///
/// Everything here works on an [ImportFileSystem] and touches only paths
/// below the downloads root:
/// * a target must be written without `.`, `..` or empty segments and lie
///   strictly under the root;
/// * a target whose resolved path differs from "resolved parent + its name"
///   is a symbolic link (or sits behind one) and is never followed or
///   deleted;
/// * a failing delete never throws out of the sweep: the leftover has no
///   entry, so the next launch finds and retries it (the leftover is its own
///   retry marker).
library;

import '../../library/import/import_file_system.dart';
import 'download_file_remover.dart';
import 'download_manager.dart' show DownloadPaths;

/// What the sweep needs to know about one stored entry.
final class SweepEntry {
  const SweepEntry({
    required this.id,
    required this.fileCount,
    required this.isActive,
    this.isFinished = false,
  });

  final String id;

  /// Number of files of the entry; `<n>.part` is kept for `n` below it.
  final int fileCount;

  /// The entry is `active`: a transfer or finishing step may be writing, so
  /// its folder is left alone (the restart recovery of task 3.13 re-queues
  /// it; the next launch sweeps it).
  final bool isActive;

  /// The entry is handed off: nothing in its folder is needed any more
  /// (task 3.13), so the whole folder goes.
  final bool isFinished;
}

/// What a sweep did.
final class DownloadSweepReport {
  const DownloadSweepReport({this.removed = const [], this.failed = const []});

  /// Paths deleted.
  final List<String> removed;

  /// Paths whose deletion failed; they are found again at the next launch.
  final List<String> failed;
}

/// Deletes under the downloads root only, and sweeps orphans.
final class DownloadCleanup implements DownloadFileRemover {
  DownloadCleanup(this._fs, this._paths);

  final ImportFileSystem _fs;
  final DownloadPaths _paths;

  static final _partName = RegExp(r'^([0-9]{1,6})\.part$');

  @override
  Future<void> deleteFile(String path) => _guardedDelete(path);

  @override
  Future<void> deleteDirectory(String path) => _guardedDelete(path);

  Future<void> _guardedDelete(String path) async {
    final root = _paths.root;
    if (!await _isSafeBelow(root, path)) {
      throw ArgumentError.value(path, 'path', 'outside the downloads root');
    }
    await _fs.delete(path);
  }

  /// True when [path] is lexically a clean path strictly below [root] and no
  /// part of it is a symbolic link.
  Future<bool> _isSafeBelow(String root, String path) async {
    if (!path.startsWith('$root/') || path.length == root.length + 1) {
      return false;
    }
    final segments = path.substring(root.length + 1).split('/');
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) return false;
    try {
      final resolvedRoot = await _fs.resolveLinks(root);
      var resolvedParent = resolvedRoot;
      var current = root;
      for (final s in segments) {
        current = '$current/$s';
        if (await _fs.stat(current) == null) return true; // nothing there
        final resolved = await _fs.resolveLinks(current);
        if (resolved != '$resolvedParent/$s') return false;
        resolvedParent = resolved;
      }
      return true;
    } on Object {
      return false;
    }
  }

  /// Removes, below the downloads root only: entry folders (and loose
  /// `.part` files) no entry in [entries] refers to; a finished entry's whole
  /// folder; in another known entry's folder everything except `<n>.part`
  /// (n below its file count) and `staged`.
  /// Active entries
  /// and the ones [isBusy] names are skipped. Never throws.
  Future<DownloadSweepReport> sweep(
    List<SweepEntry> entries, {
    required bool Function(String entryId) isBusy,
  }) async {
    final removed = <String>[];
    final failed = <String>[];
    Future<void> remove(String path) async {
      try {
        await _guardedDelete(path);
        removed.add(path);
      } on Object {
        failed.add(path);
      }
    }

    final root = _paths.root;
    final List<String> names;
    try {
      final info = await _fs.stat(root);
      if (info == null || info.isFile) return const DownloadSweepReport();
      names = await _fs.list(root);
    } on Object {
      return const DownloadSweepReport();
    }
    final byId = {for (final e in entries) e.id: e};
    for (final name in names) {
      if (name.isEmpty || name == '.' || name == '..') continue;
      final path = '$root/$name';
      final entry = byId[name];
      if (entry == null) {
        // Not an entry's folder: ours only when it looks like one (a safe
        // host-generated id) or is a loose part file.
        if (_looksLikeEntryFolder(name) || name.endsWith('.part')) {
          await remove(path);
        }
        continue;
      }
      if (entry.isActive || isBusy(entry.id)) continue;
      if (!await _isSafeBelow(root, path)) continue;
      if (entry.isFinished) {
        await remove(path);
        continue;
      }
      final List<String> inside;
      try {
        inside = await _fs.list(path);
      } on Object {
        continue;
      }
      for (final child in inside) {
        if (child == 'staged') {
          await _sweepStaged('$path/staged', remove);
          continue;
        }
        final part = _partName.firstMatch(child);
        if (part != null && int.parse(part.group(1)!) < entry.fileCount) {
          continue;
        }
        await remove('$path/$child');
      }
    }
    return DownloadSweepReport(removed: removed, failed: failed);
  }

  /// Stale temporary outputs of decryption inside `staged` (a crash left
  /// them; decryption starts again from the part file).
  Future<void> _sweepStaged(
    String staged,
    Future<void> Function(String path) remove,
  ) async {
    final List<String> names;
    try {
      names = await _fs.list(staged);
    } on Object {
      return;
    }
    for (final name in names) {
      if (name.endsWith('.decrypting')) await remove('$staged/$name');
    }
  }

  bool _looksLikeEntryFolder(String name) {
    try {
      _paths.entryDirectory(name);
      return true;
    } on ArgumentError {
      return false;
    }
  }
}
