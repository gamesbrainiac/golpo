/// A [DownloadStore] that reports which entries changed (task 3.15), so the
/// download book source follows the manager without polling.
///
/// Every state or progress change of the manager is one
/// `DownloadStore.update` (persist, then act), so the committed writes are
/// the manager's events: wrap the store the manager is given and pass
/// [ObservedDownloadStore.changes] to `DownloadBookSource`. Progress writes
/// are already throttled by the manager to one per
/// `DownloadLimits.progressFlushInterval` per file.
library;

import 'dart:async';

import '../../library/db/tables.dart' show DownloadEntryState, DownloadKind;
import 'download_models.dart';
import 'download_store.dart';

/// Wraps a store and reports the id of every entry written or removed.
final class ObservedDownloadStore implements DownloadStore {
  ObservedDownloadStore(this._inner);

  final DownloadStore _inner;
  final StreamController<String> _changes = StreamController.broadcast();

  /// The id of an entry each time it was enqueued, updated or removed, after
  /// the write committed. Asynchronous: a listener runs after the writer
  /// has moved on, so it reads the store for the current state.
  Stream<String> get changes => _changes.stream;

  /// Stops reporting; the wrapped store stays usable.
  Future<void> close() => _changes.close();

  void _report(String entryId) {
    if (!_changes.isClosed) _changes.add(entryId);
  }

  @override
  Future<DownloadRecord> enqueue({
    required String id,
    required DownloadKind kind,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    required List<NewDownloadFile> files,
    String? targetBookId,
    String? author,
    String? encryptionScheme,
    String? metadataJson,
  }) async {
    final record = await _inner.enqueue(
      id: id,
      kind: kind,
      bookId: bookId,
      pluginId: pluginId,
      itemId: itemId,
      title: title,
      files: files,
      targetBookId: targetBookId,
      author: author,
      encryptionScheme: encryptionScheme,
      metadataJson: metadataJson,
    );
    _report(record.entry.id);
    return record;
  }

  @override
  Future<DownloadEntry> createPreparing({
    required String id,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    String? author,
    String? metadataJson,
    DateTime? at,
  }) async {
    final entry = await _inner.createPreparing(
      id: id,
      bookId: bookId,
      pluginId: pluginId,
      itemId: itemId,
      title: title,
      author: author,
      metadataJson: metadataJson,
      at: at,
    );
    _report(id);
    return entry;
  }

  @override
  Future<DownloadRecord> attachPreparing(
    String entryId, {
    required List<NewDownloadFile> files,
    String? encryptionScheme,
    String? metadataJson,
  }) async {
    final record = await _inner.attachPreparing(
      entryId,
      files: files,
      encryptionScheme: encryptionScheme,
      metadataJson: metadataJson,
    );
    _report(entryId);
    return record;
  }

  @override
  Future<DownloadRecord?> find(String id) => _inner.find(id);

  @override
  Future<DownloadRecord?> findByBook(String bookId) =>
      _inner.findByBook(bookId);

  @override
  Future<List<DownloadEntry>> findOpenByTitle(String pluginId, String itemId) =>
      _inner.findOpenByTitle(pluginId, itemId);

  @override
  Future<List<DownloadEntry>> queue({Set<DownloadEntryState>? states}) =>
      _inner.queue(states: states);

  @override
  Future<List<DownloadFileEntry>> files(String entryId) =>
      _inner.files(entryId);

  @override
  Future<DownloadRecord> update(
    String entryId, {
    DownloadEntryPatch? entry,
    List<DownloadFilePatch> files = const [],
  }) async {
    final record = await _inner.update(entryId, entry: entry, files: files);
    _report(entryId);
    return record;
  }

  @override
  Future<bool> delete(String entryId) async {
    final removed = await _inner.delete(entryId);
    if (removed) _report(entryId);
    return removed;
  }
}
