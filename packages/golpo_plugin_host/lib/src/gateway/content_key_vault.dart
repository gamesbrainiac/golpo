/// The downloader's view of host-owned content keys (add-search-and-
/// downloads task 3.9; design D9; add-plugin-runtime design D6, W6).
///
/// One key serves a whole book (the contract), so it lives in the
/// [ContentKeyStore] under `golpo.book.<bookId>.key` (the entry's book id)
/// and is deleted when the entry is handed off or cancelled
/// ([deleteEntry]); a staged file alone does not delete it while other
/// files of the book still need it ([deleteFile] is a no-op). Per-file IVs
/// are not secret-stored: they come from the entry's descriptor, which is
/// held in memory or requested again (design D10), never from the
/// database.
library;

import 'package:golpo_core/golpo_core.dart';

import 'content_key_store.dart';

/// See the library documentation.
final class ContentKeyVault implements DownloadKeyVault {
  /// [descriptorFor] gives the entry's current descriptor (for per-file
  /// IVs), or null when there is none.
  ContentKeyVault({required this._keys, required this._descriptorFor});

  final ContentKeyStore _keys;
  final Future<DownloadDescriptor?> Function(DownloadEntry entry)
  _descriptorFor;

  @override
  Future<FileKeyMaterial?> read(DownloadEntry entry, int ordinal) async {
    final key = await _keys.read(entry.bookId);
    if (key == null) return null;
    List<int>? fileIv;
    if (key.perFile) {
      final descriptor = await _descriptorFor(entry);
      if (descriptor == null || ordinal >= descriptor.files.length) {
        return null;
      }
      fileIv = descriptor.ivForFile(ordinal);
    }
    return FileKeyMaterial.fromContentKey(key, fileIv: fileIv);
  }

  /// The book's key is shared by its files: kept until [deleteEntry].
  @override
  Future<void> deleteFile(DownloadEntry entry, int ordinal) async {}

  @override
  Future<void> deleteEntry(DownloadEntry entry) => _keys.delete(entry.bookId);

  @override
  String toString() => 'ContentKeyVault()';
}
