/// The persistent download queue (add-search-and-downloads design D8, spec
/// "Persistent download queue" and "Survival of restart and process death").
///
/// Judgement calls where the design is silent (the simplest safe option):
/// * Download rows are device-local and in no backup (the exporter writes only
///   its registered sections); a replace-mode restore leaves them alone.
/// * Deleting a book removes the `text` entries aimed at it with their files
///   (foreign key, cascade). An audiobook entry has no library book yet, so
///   deleting other books never touches it. The manager removes part files of
///   a removed entry; the store only keeps rows.
library;

import 'package:drift/drift.dart';

import '../../library/db/library_database.dart';
import '../../library/db/tables.dart';
import '../../playback/clock.dart';
import 'download_models.dart';

/// Reads and writes the queue. Every method that changes more than one row
/// does it in one transaction: an entry and its files change together or not
/// at all.
abstract interface class DownloadStore {
  /// Persists a new entry (state `queued`, at the end of the queue) and its
  /// files (state `pending`) in one transaction. Throws [StateError] when
  /// [files] is empty, when an audiobook names a [targetBookId], or when
  /// [id] or [bookId] is already used.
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
  });

  /// Persists a new audiobook entry in state `preparing` (design D15): no
  /// files, at the end of the queue, `enqueued_at` [at] (the first preparing
  /// answer; the store's clock when null), [metadataJson] the kept detail.
  /// Throws [StateError] when [id] or [bookId] is already used.
  Future<DownloadEntry> createPreparing({
    required String id,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    String? author,
    String? metadataJson,
    DateTime? at,
  });

  /// Attaches the accepted descriptor's [files] (state `pending`) to the
  /// `preparing` entry [entryId] and makes it `queued` at the end of the
  /// queue, in ONE transaction: same id, same book id, no second entry.
  /// [metadataJson] REPLACES the kept preparing detail. Throws [StateError]
  /// (and changes nothing) when the entry is not `preparing` or [files] is
  /// empty.
  Future<DownloadRecord> attachPreparing(
    String entryId, {
    required List<NewDownloadFile> files,
    String? encryptionScheme,
    String? metadataJson,
  });

  /// The entry [id] with its files, or null.
  Future<DownloadRecord?> find(String id);

  /// The entry that owns [bookId], or null.
  Future<DownloadRecord?> findByBook(String bookId);

  /// Entries for this plugin title that are not finished, oldest first (the
  /// manager merges a repeat enqueue into one of them).
  Future<List<DownloadEntry>> findOpenByTitle(String pluginId, String itemId);

  /// Entries in queue order (first in, first out), optionally only those in
  /// [states]. No files.
  Future<List<DownloadEntry>> queue({Set<DownloadEntryState>? states});

  /// The files of [entryId], by ordinal.
  Future<List<DownloadFileEntry>> files(String entryId);

  /// Applies [entry] and [files] to [entryId] in one transaction and stamps
  /// `updated_at`. Throws [StateError] (and changes nothing) when the entry or
  /// any named file does not exist.
  Future<DownloadRecord> update(
    String entryId, {
    DownloadEntryPatch? entry,
    List<DownloadFilePatch> files = const [],
  });

  /// Removes the entry and its files; false when it did not exist.
  Future<bool> delete(String entryId);
}

/// [DownloadStore] on the `downloads` and `download_files` tables.
final class DriftDownloadStore implements DownloadStore {
  /// Creates the store; [clock] stamps `enqueued_at` and `updated_at`.
  DriftDownloadStore(this._db, {required this.clock});

  final LibraryDatabase _db;

  /// The time source.
  final Clock clock;

  int _stamp() => clock.now().toUtc().millisecondsSinceEpoch;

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
    if (files.isEmpty) throw StateError('A download needs at least one file');
    if (kind == DownloadKind.audiobook && targetBookId != null) {
      throw StateError('An audiobook entry has no target book');
    }
    return _db.transaction(() async {
      final now = _stamp();
      final maxRow = await _db
          .customSelect('SELECT MAX(queue_order) AS m FROM downloads')
          .getSingle();
      final order = (maxRow.read<int?>('m') ?? 0) + 1;
      try {
        await _db
            .into(_db.downloads)
            .insert(
              DownloadsCompanion.insert(
                id: id,
                kind: kind,
                bookId: bookId,
                targetBookId: Value(targetBookId),
                pluginId: pluginId,
                itemId: itemId,
                title: title,
                author: Value(author),
                state: DownloadEntryState.queued,
                queueOrder: order,
                encryptionScheme: Value(encryptionScheme),
                metadataJson: Value(metadataJson),
                enqueuedAt: now,
                updatedAt: now,
              ),
            );
      } on Object catch (e) {
        throw StateError('Cannot enqueue download $id: $e');
      }
      for (var i = 0; i < files.length; i++) {
        await _db
            .into(_db.downloadFiles)
            .insert(
              DownloadFilesCompanion.insert(
                entryId: id,
                ordinal: i,
                state: DownloadFileState.pending,
                sizeBytes: files[i].sizeBytes,
                sha256: Value(files[i].sha256),
                mimeType: files[i].mimeType,
                updatedAt: now,
              ),
            );
      }
      return (await find(id))!;
    });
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
  }) => _db.transaction(() async {
    final now = _stamp();
    final maxRow = await _db
        .customSelect('SELECT MAX(queue_order) AS m FROM downloads')
        .getSingle();
    final order = (maxRow.read<int?>('m') ?? 0) + 1;
    try {
      await _db
          .into(_db.downloads)
          .insert(
            DownloadsCompanion.insert(
              id: id,
              kind: DownloadKind.audiobook,
              bookId: bookId,
              pluginId: pluginId,
              itemId: itemId,
              title: title,
              author: Value(author),
              state: DownloadEntryState.preparing,
              queueOrder: order,
              metadataJson: Value(metadataJson),
              enqueuedAt: at?.toUtc().millisecondsSinceEpoch ?? now,
              updatedAt: now,
            ),
          );
    } on Object catch (e) {
      throw StateError('Cannot create preparing download $id: $e');
    }
    return _entry(
      await (_db.select(
        _db.downloads,
      )..where((t) => t.id.equals(id))).getSingle(),
    );
  });

  @override
  Future<DownloadRecord> attachPreparing(
    String entryId, {
    required List<NewDownloadFile> files,
    String? encryptionScheme,
    String? metadataJson,
  }) {
    if (files.isEmpty) throw StateError('A download needs at least one file');
    return _db.transaction(() async {
      final now = _stamp();
      final maxRow = await _db
          .customSelect('SELECT MAX(queue_order) AS m FROM downloads')
          .getSingle();
      final order = (maxRow.read<int?>('m') ?? 0) + 1;
      final changed =
          await (_db.update(_db.downloads)..where(
                (t) =>
                    t.id.equals(entryId) &
                    t.state.equalsValue(DownloadEntryState.preparing),
              ))
              .write(
                DownloadsCompanion(
                  state: const Value(DownloadEntryState.queued),
                  stateReason: const Value(null),
                  attentionFix: const Value(null),
                  queueOrder: Value(order),
                  encryptionScheme: Value(encryptionScheme),
                  metadataJson: Value(metadataJson),
                  updatedAt: Value(now),
                ),
              );
      if (changed == 0) throw StateError('No preparing download $entryId');
      for (var i = 0; i < files.length; i++) {
        await _db
            .into(_db.downloadFiles)
            .insert(
              DownloadFilesCompanion.insert(
                entryId: entryId,
                ordinal: i,
                state: DownloadFileState.pending,
                sizeBytes: files[i].sizeBytes,
                sha256: Value(files[i].sha256),
                mimeType: files[i].mimeType,
                updatedAt: now,
              ),
            );
      }
      return (await find(entryId))!;
    });
  }

  @override
  Future<DownloadRecord?> find(String id) async {
    final row = await (_db.select(
      _db.downloads,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _record(row);
  }

  @override
  Future<DownloadRecord?> findByBook(String bookId) async {
    final row = await (_db.select(
      _db.downloads,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    return row == null ? null : _record(row);
  }

  @override
  Future<List<DownloadEntry>> findOpenByTitle(
    String pluginId,
    String itemId,
  ) async {
    final rows =
        await (_db.select(_db.downloads)
              ..where(
                (t) =>
                    t.pluginId.equals(pluginId) &
                    t.itemId.equals(itemId) &
                    t.state.equalsValue(DownloadEntryState.finished).not(),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.queueOrder)]))
            .get();
    return [for (final r in rows) _entry(r)];
  }

  @override
  Future<List<DownloadEntry>> queue({Set<DownloadEntryState>? states}) async {
    final query = _db.select(_db.downloads)
      ..orderBy([(t) => OrderingTerm.asc(t.queueOrder)]);
    if (states != null) {
      if (states.isEmpty) return const [];
      query.where((t) => t.state.isInValues(states));
    }
    return [for (final r in await query.get()) _entry(r)];
  }

  @override
  Future<List<DownloadFileEntry>> files(String entryId) async {
    final rows =
        await (_db.select(_db.downloadFiles)
              ..where((t) => t.entryId.equals(entryId))
              ..orderBy([(t) => OrderingTerm.asc(t.ordinal)]))
            .get();
    return [for (final r in rows) _file(r)];
  }

  @override
  Future<DownloadRecord> update(
    String entryId, {
    DownloadEntryPatch? entry,
    List<DownloadFilePatch> files = const [],
  }) => _db.transaction(() async {
    final now = _stamp();
    final p = entry;
    final changed =
        await (_db.update(
          _db.downloads,
        )..where((t) => t.id.equals(entryId))).write(
          DownloadsCompanion(
            state: Value.absentIfNull(p?.state),
            stateReason: _patch(p?.stateReason),
            attentionFix: _patch(p?.attentionFix),
            cellularOnce: Value.absentIfNull(p?.cellularOnce),
            metadataJson: _patch(p?.metadataJson),
            enqueuedAt: p?.enqueuedAt == null
                ? const Value.absent()
                : Value(p!.enqueuedAt!.toUtc().millisecondsSinceEpoch),
            finishedAt: p?.finishedAt == null
                ? const Value.absent()
                : Value(p!.finishedAt!.value?.toUtc().millisecondsSinceEpoch),
            updatedAt: Value(now),
          ),
        );
    if (changed == 0) throw StateError('No download $entryId');
    for (final f in files) {
      final n =
          await (_db.update(_db.downloadFiles)..where(
                (t) => t.entryId.equals(entryId) & t.ordinal.equals(f.ordinal),
              ))
              .write(
                DownloadFilesCompanion(
                  state: Value.absentIfNull(f.state),
                  bytesDone: Value.absentIfNull(f.bytesDone),
                  etag: _patch(f.etag),
                  lastModified: _patch(f.lastModified),
                  attempts: Value.absentIfNull(f.attempts),
                  errorCode: _patch(f.errorCode),
                  sizeBytes: Value.absentIfNull(f.sizeBytes),
                  updatedAt: Value(now),
                ),
              );
      if (n == 0) {
        throw StateError('No file ${f.ordinal} in download $entryId');
      }
    }
    return (await find(entryId))!;
  });

  @override
  Future<bool> delete(String entryId) async =>
      await (_db.delete(
        _db.downloads,
      )..where((t) => t.id.equals(entryId))).go() >
      0;

  Future<DownloadRecord> _record(DownloadRow row) async =>
      DownloadRecord(_entry(row), await files(row.id));

  static Value<String?> _patch(Patch<String>? p) =>
      p == null ? const Value.absent() : Value(p.value);

  static DateTime _time(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  static DownloadEntry _entry(DownloadRow r) => DownloadEntry(
    id: r.id,
    kind: r.kind,
    bookId: r.bookId,
    targetBookId: r.targetBookId,
    pluginId: r.pluginId,
    itemId: r.itemId,
    title: r.title,
    author: r.author,
    state: r.state,
    stateReason: r.stateReason,
    attentionFix: r.attentionFix,
    queueOrder: r.queueOrder,
    cellularOnce: r.cellularOnce,
    encryptionScheme: r.encryptionScheme,
    metadataJson: r.metadataJson,
    enqueuedAt: _time(r.enqueuedAt),
    updatedAt: _time(r.updatedAt),
    finishedAt: r.finishedAt == null ? null : _time(r.finishedAt!),
  );

  static DownloadFileEntry _file(DownloadFileRow r) => DownloadFileEntry(
    entryId: r.entryId,
    ordinal: r.ordinal,
    state: r.state,
    sizeBytes: r.sizeBytes,
    sha256: r.sha256,
    mimeType: r.mimeType,
    bytesDone: r.bytesDone,
    etag: r.etag,
    lastModified: r.lastModified,
    attempts: r.attempts,
    errorCode: r.errorCode,
    updatedAt: _time(r.updatedAt),
  );
}
