/// Removing the details a plugin filled, with the cover files that nothing
/// uses afterwards (design D9 of complete-book-details).
library;

import '../import/import_file_system.dart';
import '../import/import_pipeline.dart';
import '../library_repository.dart';
import '../relative_path.dart';
import '../storage_root.dart';

/// What [PluginDetailsCleanup.remove] did.
final class PluginDetailsCleanupResult {
  const PluginDetailsCleanupResult({
    required this.coversDeleted,
    required this.coversLeft,
  });

  /// Cover files deleted.
  final int coversDeleted;

  /// Unused cover files that could not be deleted or were refused.
  final int coversLeft;
}

/// Removes a plugin's details from the library and deletes the cover files that
/// no book refers to any more. A file is deleted only when it lies directly in
/// the app's own covers folder.
final class PluginDetailsCleanup {
  PluginDetailsCleanup({
    required LibraryRepository repository,
    required this._resolver,
    required ImportFileSystem fileSystem,
  }) : _repo = repository,
       _fs = fileSystem;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;

  /// The number of books that hold details of [pluginId].
  Future<int> books(String pluginId) =>
      _repo.countBooksWithPluginDetails(pluginId);

  /// Removes the details of [pluginId] (one transaction in the repository,
  /// which throws when it fails and then changes nothing), then the unused
  /// covers. A file that cannot be deleted is counted, never thrown.
  Future<PluginDetailsCleanupResult> remove(String pluginId) async {
    final unused = await _repo.removePluginDetails(pluginId);
    var deleted = 0;
    var left = 0;
    for (final path in unused) {
      if (await _deleteCover(path)) {
        deleted++;
      } else {
        left++;
      }
    }
    return PluginDetailsCleanupResult(coversDeleted: deleted, coversLeft: left);
  }

  Future<bool> _deleteCover(String path) async {
    final rel = RelativePath.tryParse(path);
    if (rel == null ||
        rel.segments.length != 2 ||
        rel.segments.first != ImportLayout.coversDirectory) {
      return false;
    }
    try {
      final top = _resolver.resolve(
        RelativePath.parse(ImportLayout.coversDirectory),
      );
      if (await _fs.stat(top) == null) return true;
      final root = await _fs.resolveLinks(_resolver.root.path);
      final realTop = await _fs.resolveLinks(top);
      if (!realTop.startsWith('$root/') && !realTop.startsWith('$root\\')) {
        return false;
      }
      await _fs.delete(_resolver.resolve(rel));
      return true;
    } on Object {
      return false;
    }
  }
}
