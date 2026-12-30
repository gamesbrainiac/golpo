/// Restores a backup into the library (task 1.12; add-library design
/// decisions 9 and 13, link-in-place L4).
///
/// ## Merge and replace
///
/// The spec leaves the rules open; these keep every piece of user data that
/// is in the library or in the backup wherever the two do not collide.
///
/// * **Merge** adds what the backup holds and the library does not. On any
///   conflict the library wins: a book whose id is already in the library,
///   or whose content hash equals a library book's (the same audio added
///   again), is not restored and keeps its own details, progress and feature
///   data (counted in [BackupImported.booksAlreadyInLibrary]). A backup
///   folder with the id of a library folder, or with the name of a sibling
///   library folder, is that folder: its books go into it. Restored items go
///   after the library's own items, in the backup's order. Settings the
///   library has keep their value; the others are added.
/// * **Replace** removes every book and folder of the library, with their
///   parts, chapters, progress and feature rows (the same cascade and hooks
///   as deleting them), and restores the backup's tree in its order.
///   Settings the backup holds overwrite the library's; settings the backup
///   does not hold (the excluded secrets and device paths among them) are
///   kept. No file is deleted: audio Golpo copied for a removed book stays on
///   disk (a restored book with the same id finds it again), and a linked
///   file is never touched. Grants are not released here.
///
/// Both run in one database transaction: a failure leaves the library as it
/// was, and cover files written for it are removed again.
///
/// ## Reconnecting audio
///
/// Nothing is copied, moved or imported. For each restored book:
///
/// 1. **By hash** (replace only): a library book about to be removed whose
///    content hash equals the backup book's, whose parts are all linked and
///    whose documents are verified as below, lends its document references.
/// 2. **By path**: the backup's own references. A copied part is present
///    when its file exists under `Books/<book id>/`. A linked part (L4) is
///    present only while its grant is in `persistedGrants()`, its document
///    can be read and its size matches; then the partial hashes of the
///    book's parts must give the backup's content hash.
///
/// A part that is not present is restored as "File missing" with progress
/// kept. A linked part whose grant or document is gone keeps its reference,
/// so "Find the file" links it again. A linked part whose document is
/// readable but whose size or content changed cannot keep its reference
/// (the schema has no flag for "held but wrong", and the missing-file check
/// would show it as present), so it is restored without the reference, as a
/// missing part of Golpo's storage. When the hash cannot be checked (no
/// recorded hash, no document reader, or another part of the book is
/// missing) a linked part
/// whose grant, document and size check out keeps its reference.
///
/// ## Optional sections
///
/// A section the build registered is handed to its [BackupSection.restore]
/// in a savepoint of the import transaction; a failure undoes that section
/// only and is reported. A section this build does not know, or one of a
/// newer section version, is skipped with a notice. Bound-book memory
/// (`book.<id>.bound`) is never restored: a restored bound book unbinds from
/// its file names (see `LibraryBinder`).
library;

import 'dart:async';

import 'package:drift/drift.dart';

import '../availability/book_availability.dart';
import '../db/book_detail_rows.dart';
import '../db/library_database.dart';
import '../db/library_feature.dart';
import '../db/played_rows.dart';
import '../db/tables.dart';
import '../drift_library_repository.dart';
import '../import/content_hash.dart';
import '../import/import_file_system.dart';
import '../import/zip_import.dart' show ZipInflaterFactory;
import '../linked/document_access.dart';
import '../linked/linked_document_reader.dart';
import '../models.dart';
import '../normalize.dart';
import '../progress_store.dart';
import '../relative_path.dart';
import '../settings_store.dart';
import '../storage_root.dart';
import 'backup_exporter.dart';
import 'backup_reader.dart';
import 'backup_section.dart';

/// Why something in a backup was left out or needs the user's attention.
enum BackupImportNoticeKind {
  /// An optional section this build does not know was skipped.
  unknownSectionSkipped,

  /// An optional section written by a newer version of its feature was
  /// skipped.
  sectionNewerVersion,

  /// A known optional section that this build cannot restore was skipped.
  sectionNotRestorable,

  /// An optional section failed to restore; its changes were undone.
  sectionFailed,

  /// Books were restored as "File missing".
  filesMissing,

  /// A cover image could not be restored; the book has no cover.
  coverSkipped,

  /// A section restored but reported something (for example rows it left
  /// out).
  sectionNote,
}

/// Something the user is told after an import.
final class BackupImportNotice {
  const BackupImportNotice(this.kind, this.message, {this.sectionId});

  final BackupImportNoticeKind kind;

  /// English sentence for the summary.
  final String message;

  /// The section concerned, if any.
  final String? sectionId;

  @override
  String toString() => 'BackupImportNotice(${kind.name}: $message)';
}

/// How an import ended.
sealed class BackupImportResult {
  const BackupImportResult();
}

/// The backup was restored.
final class BackupImported extends BackupImportResult {
  const BackupImported({
    required this.mode,
    required this.formatVersion,
    required this.foldersRestored,
    required this.restoredBookIds,
    required this.booksAlreadyInLibrary,
    required this.reconnectedBookIds,
    required this.missingBookIds,
    required this.partsReconnected,
    required this.partsMissing,
    required this.progressRestored,
    required this.settingsRestored,
    required this.coversRestored,
    required this.restoredSections,
    required this.skippedSections,
    required this.notices,
  });

  final BackupImportMode mode;

  /// The backup's format version.
  final int formatVersion;

  /// Folders written (merge: not counting folders that already existed).
  final int foldersRestored;

  /// Books written, in backup order.
  final List<String> restoredBookIds;

  /// Backup books not restored because the library already held them
  /// (merge only).
  final int booksAlreadyInLibrary;

  /// Restored books whose parts are all present.
  final List<String> reconnectedBookIds;

  /// Restored books with at least one missing part ("File missing").
  final List<String> missingBookIds;

  /// Parts linked to a present file.
  final int partsReconnected;

  /// Parts restored as missing.
  final int partsMissing;

  /// Progress rows written.
  final int progressRestored;

  /// Settings written.
  final int settingsRestored;

  /// Cover images written.
  final int coversRestored;

  /// Optional sections restored, by id.
  final List<String> restoredSections;

  /// Optional sections skipped, with the reason.
  final List<BackupSkippedSection> skippedSections;

  /// What to tell the user (skipped sections, missing files, covers).
  final List<BackupImportNotice> notices;

  /// Books written.
  int get booksRestored => restoredBookIds.length;
}

/// The file was refused; nothing changed. Show [message].
final class BackupImportRefused extends BackupImportResult {
  const BackupImportRefused(this.refusal);

  final BackupRefusal refusal;

  BackupRefusalKind get kind => refusal.kind;

  /// The sentence for the user.
  String get message => refusal.message;
}

/// Writing the library failed; the library is as it was before.
final class BackupImportFailed extends BackupImportResult {
  const BackupImportFailed(this.detail);

  /// Detail for logs.
  final String detail;
}

/// Reads a backup and restores it in merge or replace mode.
final class BackupImporter {
  BackupImporter({
    required this.database,
    required this.storage,
    required this.fileSystem,
    this.documents,
    this.linkedReader,
    BackupSectionRegistry? registry,
    this.features,
    this.progress,
    this.inflater,
    this.limits = const BackupImportLimits(),
    IdGenerator? idGenerator,
    DateTime Function()? clock,
    this.writeStepHook,
  }) : registry = registry ?? BackupSectionRegistry(),
       _newId = idGenerator ?? generateUuidV4,
       _now = clock ?? DateTime.now;

  /// The library database written in one transaction.
  final LibraryDatabase database;

  /// Resolves copied parts and covers against the storage root.
  final StorageResolver storage;

  /// The storage root's file system: copied parts are looked up and covers
  /// written through it. Audio is never written.
  final ImportFileSystem fileSystem;

  /// Grants and documents of linked parts; without it linked parts keep
  /// their references unchecked and count as missing.
  final DocumentAccess? documents;

  /// Reads linked documents for their partial hashes.
  final LinkedDocumentReader? linkedReader;

  /// The optional sections this build can restore.
  final BackupSectionRegistry registry;

  /// Feature delete hooks, run for every book replace removes.
  final LibraryFeatureRegistry? features;

  /// Flushed first, so a pending position cannot overwrite restored
  /// progress afterwards.
  final ProgressStore? progress;

  /// Inflates deflated entries (the app passes `createIoZipInflater`).
  final ZipInflaterFactory? inflater;

  /// Bounds for the backup file.
  final BackupImportLimits limits;

  /// Crash simulation in tests: called after each write stage inside the
  /// transaction.
  final WriteStepHook? writeStepHook;

  final IdGenerator _newId;
  final DateTime Function() _now;

  /// Restores the backup at [path] on [source] in [mode]. Never throws for
  /// an expected problem: the outcome is the returned result.
  Future<BackupImportResult> import(
    ImportFileSystem source,
    String path, {
    required BackupImportMode mode,
  }) async {
    final BackupArchive archive;
    try {
      archive = await openBackup(
        source,
        path,
        limits: limits,
        inflater: inflater,
      );
    } on BackupRefusal catch (r) {
      return BackupImportRefused(r);
    }
    try {
      return await _restore(archive, mode);
    } on Object catch (e) {
      // Reading the library or checking files failed before anything was
      // written (a failure while writing is handled inside `_restore`).
      return BackupImportFailed('Restoring the library failed: $e');
    } finally {
      await archive.close();
    }
  }

  Future<BackupImportResult> _restore(
    BackupArchive archive,
    BackupImportMode mode,
  ) async {
    try {
      await progress?.flush();
    } on Object catch (e) {
      return BackupImportFailed('Saving pending progress failed: $e');
    }
    final local = await _LocalLibrary.read(database);
    final notices = <BackupImportNotice>[];
    final skippedSections = <BackupSkippedSection>[];

    // Which books are restored.
    final restored = <BackupBookRecord>[];
    var alreadyInLibrary = 0;
    final restoredIds = <String>{};
    for (final book in archive.books) {
      if (mode == BackupImportMode.merge &&
          (local.kinds.containsKey(book.id) ||
              (book.contentHash != null &&
                  local.bookIdsByHash.containsKey(book.contentHash)))) {
        alreadyInLibrary++;
        continue;
      }
      restored.add(book);
      restoredIds.add(book.id);
    }

    // Where their audio is.
    final checker = _LinkChecker(this);
    await checker.load([
      for (final b in restored) ...b.files,
      if (mode == BackupImportMode.replace)
        for (final parts in local.linkedPartsByBook.values) ...parts,
    ]);
    final plans = <String, _BookPlan>{};
    for (final book in restored) {
      plans[book.id] = await _plan(book, mode, local, checker);
    }

    // The optional sections, read before the transaction.
    final sections = <(BackupSection, BackupSectionImport)>[];
    for (final s in archive.manifest.optionalSections) {
      final section = registry[s.id];
      if (section == null) {
        skippedSections.add(BackupSkippedSection(s.id, 'unknown section'));
        notices.add(
          BackupImportNotice(
            BackupImportNoticeKind.unknownSectionSkipped,
            'The backup holds data ("${s.id}") this version of Golpo does '
            'not know. It was skipped.',
            sectionId: s.id,
          ),
        );
        continue;
      }
      if (s.version > section.version) {
        skippedSections.add(
          BackupSkippedSection(s.id, 'section version ${s.version} is newer'),
        );
        notices.add(
          BackupImportNotice(
            BackupImportNoticeKind.sectionNewerVersion,
            'The "${s.id}" data was made by a newer version of Golpo. It was '
            'skipped.',
            sectionId: s.id,
          ),
        );
        continue;
      }
      try {
        sections.add((section, await archive.readSection(s)));
      } on Object catch (e) {
        skippedSections.add(BackupSkippedSection(s.id, '$e'));
        notices.add(_sectionFailed(s.id));
      }
    }

    // Covers, written before the transaction and removed if it fails.
    final writtenCovers = <String>[];
    var covers = 0;
    for (final book in restored) {
      final target = _coverTarget(book);
      if (target == null) continue;
      try {
        if (await fileSystem.stat(target) != null) continue; // never replaced
        final bytes = await archive.readCover(book.id);
        if (bytes == null) continue;
        await _writeCover(target, bytes);
        writtenCovers.add(target);
        covers++;
      } on Object {
        notices.add(
          BackupImportNotice(
            BackupImportNoticeKind.coverSkipped,
            'The cover of "${book.title}" could not be restored.',
          ),
        );
      }
    }

    final restoredSections = <String>[];
    final counts = _Counts();
    try {
      await database.transaction(() async {
        await _write(
          archive,
          mode,
          local,
          restored,
          plans,
          restoredIds,
          counts,
        );
        final sectionNotes = <String>[];
        final context = BackupRestoreContext(
          mode: mode,
          formatVersion: archive.manifest.formatVersion,
          restoredBookIds: Set.unmodifiable(restoredIds),
          database: database,
          notes: sectionNotes,
        );
        for (final (section, data) in sections) {
          try {
            sectionNotes.clear();
            await database.transaction(() => section.restore(data, context));
            restoredSections.add(section.id);
            for (final message in sectionNotes) {
              notices.add(
                BackupImportNotice(
                  BackupImportNoticeKind.sectionNote,
                  message,
                  sectionId: section.id,
                ),
              );
            }
          } on BackupSectionRestoreUnsupported {
            skippedSections.add(
              BackupSkippedSection(section.id, 'cannot be restored'),
            );
            notices.add(
              BackupImportNotice(
                BackupImportNoticeKind.sectionNotRestorable,
                'This version of Golpo cannot restore the "${section.id}" '
                'data. It was skipped.',
                sectionId: section.id,
              ),
            );
          } on Object catch (e) {
            skippedSections.add(BackupSkippedSection(section.id, '$e'));
            notices.add(_sectionFailed(section.id));
          }
        }
        await _step('sections-restored');
      });
    } on Object catch (e) {
      for (final path in writtenCovers) {
        try {
          await fileSystem.delete(path);
        } on Object {
          // A leftover cover file is harmless; the result reports the failure.
        }
      }
      return BackupImportFailed('Restoring the library failed: $e');
    }

    final reconnected = <String>[];
    final missing = <String>[];
    var partsReconnected = 0;
    var partsMissing = 0;
    for (final book in restored) {
      final plan = plans[book.id]!;
      partsReconnected += plan.present;
      partsMissing += plan.missing;
      if (plan.missing > 0) {
        missing.add(book.id);
      } else if (plan.present > 0) {
        reconnected.add(book.id);
      }
    }
    if (missing.isNotEmpty) {
      notices.add(
        BackupImportNotice(
          BackupImportNoticeKind.filesMissing,
          missing.length == 1
              ? 'One book was restored as "File missing". Use "Find the file" '
                    'to play it again.'
              : '${missing.length} books were restored as "File missing". '
                    'Use "Find the file" to play them again.',
        ),
      );
    }
    return BackupImported(
      mode: mode,
      formatVersion: archive.manifest.formatVersion,
      foldersRestored: counts.folders,
      restoredBookIds: [for (final b in restored) b.id],
      booksAlreadyInLibrary: alreadyInLibrary,
      reconnectedBookIds: reconnected,
      missingBookIds: missing,
      partsReconnected: partsReconnected,
      partsMissing: partsMissing,
      progressRestored: counts.progress,
      settingsRestored: counts.settings,
      coversRestored: covers,
      restoredSections: restoredSections,
      skippedSections: skippedSections,
      notices: notices,
    );
  }

  static BackupImportNotice _sectionFailed(String id) => BackupImportNotice(
    BackupImportNoticeKind.sectionFailed,
    'The "$id" data could not be restored. It was skipped.',
    sectionId: id,
  );

  Future<void> _step(String name) async => writeStepHook?.call(name);

  /// Where the cover of [book] goes: only `Covers/<file>` under the storage
  /// root, so a backup can never place a file among the audio.
  String? _coverTarget(BackupBookRecord book) {
    final cover = book.coverPath;
    if (cover == null) return null;
    final path = RelativePath.tryParse(cover);
    if (path == null ||
        path.segments.length != 2 ||
        path.segments.first != 'Covers') {
      return null;
    }
    return storage.resolve(path);
  }

  Future<void> _writeCover(String target, Uint8List bytes) async {
    final slash = target.lastIndexOf('/');
    if (slash > 0) {
      await fileSystem.createDirectory(
        target.substring(0, slash),
        recursive: true,
      );
    }
    final temp = '$target.restore.part';
    final writer = await fileSystem.createWrite(temp);
    try {
      await writer.write(bytes, bytes.length);
      await writer.flush();
    } finally {
      await writer.close();
    }
    try {
      await fileSystem.rename(temp, target);
    } on Object {
      await fileSystem.delete(temp);
      rethrow;
    }
  }

  Future<_BookPlan> _plan(
    BackupBookRecord book,
    BackupImportMode mode,
    _LocalLibrary local,
    _LinkChecker checker,
  ) async {
    final hash = book.contentHash;
    // 1. By hash: a library book that replace removes lends its links.
    if (mode == BackupImportMode.replace && hash != null) {
      for (final id in local.bookIdsByHash[hash] ?? const <String>[]) {
        final parts = local.linkedPartsByBook[id];
        if (id == book.id ||
            parts == null ||
            parts.length != book.files.length ||
            parts.isEmpty) {
          continue;
        }
        final states = await checker.check(id, parts, hash, strict: true);
        if (states.every((s) => s == _PartState.present)) {
          return _BookPlan(
            [
              for (var i = 0; i < book.files.length; i++)
                BookFile(
                  id: book.files[i].id,
                  index: i,
                  relativePath: parts[i].relativePath,
                  durationMs: book.files[i].durationMs,
                  sizeBytes: parts[i].sizeBytes,
                  link: parts[i].link,
                ),
            ],
            book.files.length,
            0,
            [for (final p in parts) p.link!],
          );
        }
      }
    }
    // 2. By path: the backup's own references.
    final states = await checker.check(book.id, book.files, hash);
    var present = 0;
    final files = <BookFile>[];
    final held = <LinkedLocation>[];
    for (var i = 0; i < book.files.length; i++) {
      final f = book.files[i];
      switch (states[i]) {
        case _PartState.present:
          present++;
          files.add(f);
          if (f.link != null) held.add(f.link!);
        case _PartState.absent:
          files.add(f);
        case _PartState.changed:
          // Held and readable, but not the backed-up file: no reference.
          files.add(
            BookFile(
              id: f.id,
              index: f.index,
              relativePath: f.relativePath,
              durationMs: f.durationMs,
              sizeBytes: f.sizeBytes,
            ),
          );
      }
    }
    return _BookPlan(files, present, files.length - present, held);
  }

  Future<void> _write(
    BackupArchive archive,
    BackupImportMode mode,
    _LocalLibrary local,
    List<BackupBookRecord> restored,
    Map<String, _BookPlan> plans,
    Set<String> restoredIds,
    _Counts counts,
  ) async {
    final db = database;
    final replace = mode == BackupImportMode.replace;
    if (replace) {
      final hooks = features;
      if (hooks != null && hooks.hasDeleteHooks) {
        for (final id in local.bookIds) {
          await hooks.runBookDeleted(db, id);
        }
      }
      await db.delete(db.items).go();
      await _step('library-cleared');
    }

    final usedPartIds = replace ? <String>{} : await _ids('book_parts');
    final usedChapterIds = replace ? <String>{} : await _ids('chapters');
    final nextOrder = <String?, int>{};
    Future<int> order(String? parentId) async {
      final next =
          nextOrder[parentId] ?? (replace ? 0 : local.childCount(parentId));
      nextOrder[parentId] = next + 1;
      return next;
    }

    // Backup folder id -> the folder it is in this library (null: root).
    final folderMap = <String, String?>{};
    final createdFolders = <(String?, String), String>{};
    String? mapped(String? backupParent) =>
        backupParent == null ? null : folderMap[backupParent];

    for (final item in archive.items) {
      final parentId = mapped(item.parentId);
      switch (item) {
        case BackupFolderRecord():
          final key = normalizeTitle(item.title);
          if (!replace) {
            final existingKind = local.kinds[item.id];
            if (existingKind == ItemKind.folder) {
              folderMap[item.id] = item.id;
              continue;
            }
            final sibling =
                local.folderNamed(parentId, key) ??
                createdFolders[(parentId, key)];
            if (sibling != null) {
              folderMap[item.id] = sibling;
              continue;
            }
          }
          final id = !replace && local.kinds.containsKey(item.id)
              ? _newId()
              : item.id;
          await db
              .into(db.items)
              .insert(
                ItemsCompanion.insert(
                  id: id,
                  kind: ItemKind.folder,
                  title: item.title,
                  addedAt: item.addedAt,
                  parentId: Value(parentId),
                  sortOrder: Value(await order(parentId)),
                  titleNormalized: Value(key),
                ),
              );
          folderMap[item.id] = id;
          createdFolders[(parentId, key)] = id;
          counts.folders++;
        case BackupBookRecord():
          if (!restoredIds.contains(item.id)) continue;
          await _insertBook(
            item,
            plans[item.id]!,
            parentId,
            await order(parentId),
            usedPartIds,
            usedChapterIds,
          );
      }
    }
    await _step('items-inserted');

    for (final book in restored) {
      final p = archive.progress[book.id];
      if (p == null) continue;
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: book.id,
              positionMs: Value(p.positionMs),
              finished: Value(p.finished),
              positionBeforeFinishMs: Value(p.positionBeforeFinishMs),
              lastPauseAt: Value(p.lastPauseAt),
              speed: Value(p.speed),
              lastPlayedAt: Value(p.lastPlayedAt),
            ),
            mode: InsertMode.insertOrReplace,
          );
      await addPlayedRows(db, book.id, archive.played[book.id] ?? const []);
      await writeHeardBefore(db, book.id, archive.heardBefore[book.id]);
      counts.progress++;
    }
    await _step('progress-inserted');

    final existingKeys = replace
        ? const <String>{}
        : {for (final r in await db.select(db.settings).get()) r.key};
    for (final MapEntry(:key, :value) in archive.settings.entries) {
      if (!_restorableSetting(key, value, restoredIds)) continue;
      if (existingKeys.contains(key)) continue; // merge: the library wins
      await db
          .into(db.settings)
          .insert(
            SettingsCompanion.insert(key: key, value: value),
            mode: InsertMode.insertOrReplace,
          );
      counts.settings++;
    }
    if (replace) {
      // Per-book memory of books that are gone, as `delete` removes it.
      await db.customStatement(
        "DELETE FROM settings WHERE key LIKE 'book.%.edited' AND "
        'substr(key, 6, length(key) - 12) NOT IN (SELECT id FROM items)',
      );
      await db.customStatement(
        "DELETE FROM settings WHERE key LIKE 'book.%.bound' AND "
        'substr(key, 6, length(key) - 11) NOT IN (SELECT id FROM items)',
      );
      await db.customStatement(
        "DELETE FROM settings WHERE key LIKE 'book.%.copies' AND "
        'substr(key, 6, length(key) - 12) NOT IN (SELECT id FROM items)',
      );
      await db.customStatement(
        "DELETE FROM settings WHERE key LIKE 'book.%.removed' AND "
        'substr(key, 6, length(key) - 13) NOT IN (SELECT id FROM items)',
      );
    }
    await _step('settings-inserted');
  }

  static final _perBookKey = RegExp(r'^book\.([^.]+)\.(.+)$');

  bool _restorableSetting(String key, String value, Set<String> restoredIds) {
    if (key.isEmpty ||
        key.length > maxSettingKeyLength ||
        key.runes.any((r) => r < 0x20 || (r >= 0x7F && r <= 0x9F))) {
      return false;
    }
    if (isBackupSettingExcluded(
      key,
      value,
      storageRootPath: storage.root.path,
    )) {
      return false;
    }
    final perBook = _perBookKey.firstMatch(key);
    if (perBook != null) {
      // Bound-book memory and the paths of a removed copy (this device's
      // files) are not part of a backup; other per-book keys follow their
      // book.
      if (const {'bound', 'removed'}.contains(perBook.group(2))) return false;
      return restoredIds.contains(perBook.group(1));
    }
    return true;
  }

  Future<Set<String>> _ids(String table) async {
    final rows = await database.customSelect('SELECT id FROM $table').get();
    return {for (final r in rows) r.read<String>('id')};
  }

  String _freshId(String wanted, Set<String> used) {
    var id = wanted;
    while (id.isEmpty || used.contains(id)) {
      id = _newId();
    }
    used.add(id);
    return id;
  }

  Future<void> _insertBook(
    BackupBookRecord book,
    _BookPlan plan,
    String? parentId,
    int sortOrder,
    Set<String> usedPartIds,
    Set<String> usedChapterIds,
  ) async {
    final db = database;
    await db
        .into(db.items)
        .insert(
          ItemsCompanion.insert(
            id: book.id,
            kind: ItemKind.book,
            title: book.title,
            addedAt: book.addedAt,
            parentId: Value(parentId),
            sortOrder: Value(sortOrder),
            titleNormalized: Value(normalizeTitle(book.title)),
            author: Value(book.author),
            authorNormalized: Value(normalizeTitle(book.author ?? '')),
            coverPath: Value(book.coverPath),
            sourceId: Value(book.sourceId),
            sourceUrl: Value(book.sourceUrl),
            contentHash: Value(book.contentHash),
          ),
        );
    for (final detail in book.details) {
      await writeBookDetailRow(db, book.id, detail);
    }
    for (final f in plan.files) {
      final link = f.link;
      await db
          .into(db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: _freshId(f.id, usedPartIds),
              bookId: book.id,
              partIndex: f.index,
              relativePath: f.relativePath,
              durationMs: Value(f.durationMs),
              sizeBytes: Value(f.sizeBytes),
              documentUri: Value(link?.documentUri),
              grantUri: Value(link?.grantUri),
              displayName: Value(link?.displayName),
              modifiedAtMs: Value(link?.modifiedAt.millisecondsSinceEpoch),
            ),
          );
    }
    for (final link in plan.heldLinks) {
      await db
          .into(db.linkedGrants)
          .insert(
            LinkedGrantsCompanion.insert(
              uri: link.grantUri,
              kind: link.grantUri == link.documentUri ? 'document' : 'tree',
              takenAt: _now().millisecondsSinceEpoch,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    for (final c in book.chapters) {
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: _freshId(c.id, usedChapterIds),
              bookId: book.id,
              chapterIndex: c.index,
              title: c.title,
              startMs: c.startMs,
              endMs: c.endMs,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }
}

final class _Counts {
  int folders = 0;
  int progress = 0;
  int settings = 0;
}

/// The parts to store for a book and how many are present.
final class _BookPlan {
  _BookPlan(this.files, this.present, this.missing, this.heldLinks);

  final List<BookFile> files;
  final int present;
  final int missing;

  /// Links whose grants are recorded in `linked_grants` (present ones; a
  /// grant that is not held is not recorded).
  final List<LinkedLocation> heldLinks;
}

enum _PartState { present, absent, changed }

/// Checks parts against the storage root and the document grants.
final class _LinkChecker {
  _LinkChecker(this._importer);

  final BackupImporter _importer;
  Set<String>? _held;
  final Map<String, DocumentStat> _stats = {};

  static const _statBatch = 100;

  /// Reads the held grants once and stats every linked document of [parts].
  Future<void> load(List<BookFile> parts) async {
    final documents = _importer.documents;
    final uris = {
      for (final p in parts)
        if (p.link != null) p.link!.documentUri,
    }.toList();
    if (documents == null || uris.isEmpty) return;
    try {
      _held = {for (final g in await documents.persistedGrants()) g.uri};
      for (var i = 0; i < uris.length; i += _statBatch) {
        final batch = uris.sublist(
          i,
          i + _statBatch > uris.length ? uris.length : i + _statBatch,
        );
        for (final s in await documents.stat(batch)) {
          _stats[s.uri] = s;
        }
      }
    } on Object {
      // Unknown: linked parts are restored with their references, as missing
      // until the next check finds them.
      _held = null;
      _stats.clear();
    }
  }

  /// The state of each of [parts] of the book [bookId] (copied parts live
  /// under its directory). With [expectedHash] and every part present, the
  /// partial hashes must give it, or every linked part is `changed`.
  /// [strict]: an unverifiable hash makes linked parts `absent`.
  Future<List<_PartState>> check(
    String bookId,
    List<BookFile> parts,
    String? expectedHash, {
    bool strict = false,
  }) async {
    final states = <_PartState>[];
    final paths = <String?>[];
    for (final p in parts) {
      final link = p.link;
      if (link != null) {
        paths.add(null);
        final stat = _stats[link.documentUri];
        final held = _held?.contains(link.grantUri) ?? false;
        // A file that is only in a cloud service cannot be compared: it keeps
        // its reference, as a missing one does.
        if (!held || stat == null || !stat.isReadable) {
          states.add(_PartState.absent);
        } else if (stat.sizeBytes != p.sizeBytes) {
          states.add(_PartState.changed);
        } else {
          states.add(_PartState.present);
        }
        continue;
      }
      final path = _importer.storage.tryResolveStored(
        bookFileStoredPath(bookId, p.relativePath),
      );
      paths.add(path);
      ImportEntryInfo? info;
      try {
        info = path == null ? null : await _importer.fileSystem.stat(path);
      } on ImportIoException {
        info = null;
      }
      states.add(
        info != null && info.isFile ? _PartState.present : _PartState.absent,
      );
    }
    final linked = parts.any((p) => p.link != null);
    if (!linked) return states;
    final allPresent = states.every((s) => s == _PartState.present);
    String? actual;
    if (allPresent && expectedHash != null) {
      actual = await _bookHash(parts, paths);
    }
    if (actual == null) {
      if (!strict) return states;
      return [
        for (var i = 0; i < parts.length; i++)
          parts[i].link != null && states[i] == _PartState.present
              ? _PartState.absent
              : states[i],
      ];
    }
    if (actual == expectedHash) return states;
    return [
      for (var i = 0; i < parts.length; i++)
        parts[i].link != null ? _PartState.changed : states[i],
    ];
  }

  /// The content hash of [parts], or null when a part cannot be read.
  Future<String?> _bookHash(List<BookFile> parts, List<String?> paths) async {
    final documents = _importer.documents;
    final reader = _importer.linkedReader;
    final hashes = <String>[];
    try {
      for (var i = 0; i < parts.length; i++) {
        final p = parts[i];
        final link = p.link;
        if (link == null) {
          hashes.add(
            await partialContentHash(
              _importer.fileSystem,
              paths[i]!,
              p.sizeBytes,
            ),
          );
          continue;
        }
        if (documents == null || reader == null) return null;
        final opened = await documents.open(link.documentUri);
        try {
          final chunks = reader.chunks(link.documentUri, opened);
          try {
            hashes.add(await partialContentHashOf(chunks, p.sizeBytes));
          } finally {
            await chunks.close();
          }
        } finally {
          await documents.close(opened.handle);
        }
      }
    } on Object {
      return null;
    }
    return bookContentHash(hashes);
  }
}

/// What the library holds before the import.
final class _LocalLibrary {
  _LocalLibrary._();

  final Map<String, ItemKind> kinds = {};
  final Map<String, List<String>> bookIdsByHash = {};
  final List<String> bookIds = [];
  final Map<String?, int> _childCounts = {};
  final Map<(String?, String), String> _folderByName = {};

  /// Parts of books whose parts are all linked, in play order.
  final Map<String, List<BookFile>> linkedPartsByBook = {};

  int childCount(String? parentId) => _childCounts[parentId] ?? 0;

  String? folderNamed(String? parentId, String key) =>
      _folderByName[(parentId, key)];

  static Future<_LocalLibrary> read(LibraryDatabase db) async {
    final local = _LocalLibrary._();
    for (final row in await db.select(db.items).get()) {
      local.kinds[row.id] = row.kind;
      local._childCounts[row.parentId] =
          (local._childCounts[row.parentId] ?? 0) + 1;
      if (row.kind == ItemKind.folder) {
        local._folderByName[(row.parentId, row.titleNormalized)] = row.id;
        continue;
      }
      local.bookIds.add(row.id);
      final hash = row.contentHash;
      if (hash != null) (local.bookIdsByHash[hash] ??= []).add(row.id);
    }
    final parts =
        await (db.select(db.bookParts)..orderBy([
              (t) => OrderingTerm(expression: t.bookId),
              (t) => OrderingTerm(expression: t.partIndex),
            ]))
            .get();
    final byBook = <String, List<BookPart>>{};
    for (final p in parts) {
      (byBook[p.bookId] ??= []).add(p);
    }
    for (final MapEntry(key: bookId, value: rows) in byBook.entries) {
      if (rows.any((r) => r.documentUri == null || r.grantUri == null)) {
        continue;
      }
      local.linkedPartsByBook[bookId] = [
        for (final r in rows)
          BookFile(
            id: r.id,
            index: r.partIndex,
            relativePath: r.relativePath,
            durationMs: r.durationMs,
            sizeBytes: r.sizeBytes,
            link: LinkedLocation(
              documentUri: r.documentUri!,
              grantUri: r.grantUri!,
              displayName: r.displayName ?? r.relativePath,
              modifiedAt: DateTime.fromMillisecondsSinceEpoch(
                r.modifiedAtMs ?? 0,
                isUtc: true,
              ),
            ),
          ),
      ];
    }
    return local;
  }
}
