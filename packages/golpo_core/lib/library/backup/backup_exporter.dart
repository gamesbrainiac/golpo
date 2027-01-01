/// Exports the library as a versioned backup zip (JSON plus covers, no
/// audio).
///
/// Archive layout (format version 1):
///
/// - `sections/library.json`   the items tree, books with files and chapters
/// - `sections/progress.json`  playback progress per book
/// - `sections/settings.json`  library settings (secrets excluded)
/// - `sections/<id>.json`      one per registered optional section
/// - `sections/<id>/<name>`    that section's binary attachments, if any
/// - `covers/<bookId>.jpg`     cover images that exist on disk
/// - `manifest.json`           written LAST: format and schema versions, app
///   version, creation time, every section with version, entry name, size
///   and SHA-256, the cover entries with SHA-256, and the excluded settings
///
/// The manifest is last because the hashes are only known after the entries
/// are streamed; readers find it through the zip's central directory. All
/// JSON has sorted keys and items follow the library's display order, so the
/// same library and clock give identical bytes. File references are relative
/// paths. Audio files are never written.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../src/companion/listening/listening_setting.dart';
import '../../src/downloads/download_policy.dart';
import '../../src/plugins/canonical_json.dart';
import '../book_metadata.dart';
import '../import/import_file_system.dart';
import '../library_repository.dart';
import '../models.dart';
import '../progress_store.dart';
import '../relative_path.dart';
import '../settings_store.dart';
import '../storage_root.dart';
import '../watch/watched_folder.dart';
import 'backup_section.dart';
import 'zip_stream_writer.dart';

/// The backup format version this app writes.
const int backupFormatVersion = 1;

/// The `format` marker in the manifest.
const String backupFormatName = 'golpo-backup';

/// The version of the core section documents (library, progress, settings).
const int backupCoreSectionVersion = 1;

/// Words that mark a setting as a secret: such a setting is never exported.
/// The settings store lives in the library database and secure storage is
/// never part of it, so this is a safety net for keys a feature might add.
const List<String> backupSecretSettingMarkers = [
  'apikey',
  'api_key',
  'api-key',
  'oauth',
  'credential',
  'passwd',
  'password',
  'secret',
  'token',
];

/// The settings that say until when the detailed request log of a plugin is
/// on: `requestLog.detailUntil.<pluginId>` (the plugin host writes them).
const String requestLogDetailSettingPrefix = 'requestLog.detailUntil.';

/// The settings that hold the user's choice to let one plugin contact any
/// website: `plugins.anyWebsite.<pluginId>` (the plugin host writes them;
/// allow-any-host design D12).
const String pluginAnyWebsiteSettingPrefix = 'plugins.anyWebsite.';

/// What the app remembers about the AI server in the secure storage of this
/// install. Restored after a reinstall, it would vouch for what the earlier
/// install left in the keychain (add-book-summaries D17).
const String aiServerRecordSettingKey = 'aiServer.record';

/// Which AI sources there are in the secure storage of this install, which one
/// is in use, and the switches and withdrawals that belong to them. For the
/// same reason in no backup (add-book-summaries D22).
const String aiSourcesSettingKey = 'aiServer.sources';

/// "Prepare while charging" of the AI summaries, before it belonged to one AI
/// source ([aiSourcesSettingKey]). It sends text of books
/// without being asked each time, so a backup file can never turn it on.
const String summariesAheadSettingKey = 'summaries.prepareWhileCharging';

/// Whether the setting [key] with [value] stays out of a backup.
///
/// Excluded: keys containing one of [backupSecretSettingMarkers] (any case),
/// the download network settings (exact `downloads.wifiOnly` and the
/// `downloads.network.<pluginId>` keys; other `downloads.` keys stay), the
/// watched folder's `content://` tree address (only the exporting device holds
/// a permission grant for it), the per-install update-check memory
/// (`updates.`), the download hand-off memory (`download.handoff.`), the
/// memory of books whose file tags were read (`details.file-read.`), the
/// progress of a search for missing details (`details.search.`), the
/// switch of the detailed request log ([requestLogDetailSettingPrefix]), the
/// choice of any website for a plugin ([pluginAnyWebsiteSettingPrefix]),
/// the record of the AI server ([aiServerRecordSettingKey]), the list of the
/// AI sources ([aiSourcesSettingKey]), summaries ahead
/// of time ([summariesAheadSettingKey]) and
/// values that contain [storageRootPath] (a device-specific absolute
/// path; backups hold relative paths only).
bool isBackupSettingExcluded(
  String key,
  String value, {
  String? storageRootPath,
}) {
  final lower = key.toLowerCase();
  // Search history switch and per-plugin search choices describe this device.
  if (lower.startsWith('search.')) return true;
  // The watched folder is an address (and a permission grant) of this device
  // only; restored elsewhere it points at a folder nothing may read. The
  // importer applies the same rule, so an older backup that holds it is
  // ignored.
  if (key == watchedFolderTreeSettingKey) return true;
  // Per-install memory of the release check (ETag, rate-limit window) and of
  // which download hand-offs this device completed.
  if (lower.startsWith('updates.') || lower.startsWith('download.handoff.')) {
    return true;
  }
  // Which books of this device had their files' tags read for details; a
  // restored library is read again, which costs one quiet pass.
  if (lower.startsWith('details.file-read.')) return true;
  // A search for missing details that the user started on this device.
  if (lower.startsWith('details.search.')) return true;
  // Download network choices (Wi-Fi only, per plugin) describe this device.
  if (key == DownloadNetworkSettings.wifiOnlyKey ||
      key.startsWith(DownloadNetworkSettings.pluginKeyPrefix)) {
    return true;
  }
  // The pairing of an unlinked text with its preserved rows travels in the
  // `companionTexts` section, together with the rows (never alone).
  if (lower.startsWith('companion.preserved.')) return true;
  // Derived chapter-match details; the manual rows travel in that section.
  if (lower.startsWith('companion.matches.')) return true;
  // The listening switch, with its permission and language data, is this
  // device's: after a restore Golpo asks once.
  if (lower == listeningSettingKey || lower == listeningDeclinedKey) {
    return true;
  }
  // The detailed request log of a plugin is on for a day on this device.
  if (key.startsWith(requestLogDetailSettingPrefix)) return true;
  // The user decided this about a plugin on this device; a restored one asks
  // again, and a backup file can never grant it.
  if (key.startsWith(pluginAnyWebsiteSettingPrefix)) return true;
  if (key == aiServerRecordSettingKey) return true;
  if (key == aiSourcesSettingKey) return true;
  if (key == summariesAheadSettingKey) return true;
  if (backupSecretSettingMarkers.any(lower.contains)) return true;
  return storageRootPath != null &&
      storageRootPath.isNotEmpty &&
      value.contains(storageRootPath);
}

/// Where to write the backup. The caller (the app, after the user picked a
/// place) supplies it.
final class BackupDestination {
  const BackupDestination({
    required this.fileSystem,
    required this.path,
    this.freeSpaceBytes,
  });

  /// The file system holding [path].
  final ImportFileSystem fileSystem;

  /// The final file path. The archive is written to `<path>.part` and renamed
  /// on success.
  final String path;

  /// Free bytes at the destination, or null when unknown (the check is then
  /// skipped and a full disk is caught while writing).
  final Future<int?> Function()? freeSpaceBytes;
}

/// An optional section left out of the backup.
final class BackupSkippedSection {
  const BackupSkippedSection(this.id, this.reason);

  /// The section id.
  final String id;

  /// Why it was left out.
  final String reason;

  @override
  String toString() => 'BackupSkippedSection($id: $reason)';
}

/// How an export ended.
sealed class BackupExportResult {
  const BackupExportResult();
}

/// The backup file was written.
final class BackupExported extends BackupExportResult {
  const BackupExported({
    required this.path,
    required this.sizeBytes,
    required this.createdAt,
    required this.includedSections,
    required this.skippedSections,
    required this.itemCount,
    required this.bookCount,
    required this.coverCount,
  });

  /// The finished file.
  final String path;

  /// Its size in bytes.
  final int sizeBytes;

  /// The creation time written to the manifest.
  final DateTime createdAt;

  /// Ids of the sections written, core first, then optional by id.
  final List<String> includedSections;

  /// Optional sections that failed and were left out.
  final List<BackupSkippedSection> skippedSections;

  /// Books and folders written.
  final int itemCount;

  /// Books written.
  final int bookCount;

  /// Cover images written.
  final int coverCount;
}

/// The device has no room for the backup. No file is left behind.
final class BackupInsufficientStorage extends BackupExportResult {
  const BackupInsufficientStorage({
    required this.requiredBytes,
    this.availableBytes,
  });

  /// The estimated size needed (the size written so far when the disk filled
  /// during writing).
  final int requiredBytes;

  /// Free bytes reported before writing; null when the disk filled while
  /// writing.
  final int? availableBytes;
}

/// Why an export failed (other than for lack of space).
enum BackupFailureKind {
  /// A required core section could not be produced.
  requiredSectionFailed,

  /// The destination could not be written.
  writeFailed,
}

/// The export failed. No file is left behind.
final class BackupFailed extends BackupExportResult {
  const BackupFailed(this.kind, this.message, {this.sectionId});

  /// What went wrong.
  final BackupFailureKind kind;

  /// Detail for logs.
  final String message;

  /// The failing section for [BackupFailureKind.requiredSectionFailed].
  final String? sectionId;
}

/// Writes backups of the library, progress, settings and registered optional
/// sections.
final class BackupExporter {
  BackupExporter({
    required this.library,
    required this.progress,
    required this.settings,
    required this.storage,
    required this.sourceFileSystem,
    required this.now,
    required this.appVersion,
    required this.schemaVersion,
    BackupSectionRegistry? registry,
    this.deflater,
  }) : registry = registry ?? BackupSectionRegistry();

  /// The items tree.
  final LibraryRepository library;

  /// Playback progress.
  final ProgressStore progress;

  /// Settings.
  final SettingsStore settings;

  /// Resolves cover paths against the current storage root.
  final StorageResolver storage;

  /// Reads cover images from the storage root.
  final ImportFileSystem sourceFileSystem;

  /// The clock for `createdAt`.
  final DateTime Function() now;

  /// The app version string recorded in the manifest.
  final String appVersion;

  /// The database schema version recorded in the manifest.
  final int schemaVersion;

  /// Where features register optional sections.
  final BackupSectionRegistry registry;

  /// Compresses JSON entries when given (covers are stored: already JPEG).
  final ZipDeflaterFactory? deflater;

  static const _bytesPerItemEstimate = 1536;
  static const _fixedOverheadEstimate = 16 * 1024;

  /// Writes a backup to [destination]. Never throws for an expected problem:
  /// the outcome is the returned [BackupExportResult].
  Future<BackupExportResult> export(BackupDestination destination) async {
    final createdAt = now().toUtc();
    final context = BackupExportContext(
      createdAt: createdAt,
      formatVersion: backupFormatVersion,
    );

    final prepared = <PreparedBackupSection>[];
    final skipped = <BackupSkippedSection>[];
    for (final section in registry.sections) {
      try {
        prepared.add(await PreparedBackupSection.prepare(section, context));
      } on Object catch (e) {
        skipped.add(BackupSkippedSection(section.id, '$e'));
      }
    }

    final int estimate;
    try {
      await progress.flush();
      estimate = await _estimate(prepared);
    } on Object catch (e) {
      return BackupFailed(
        BackupFailureKind.requiredSectionFailed,
        'Reading the library failed: $e',
        sectionId: 'library',
      );
    }

    final free = await _freeSpace(destination);
    if (free != null && free < estimate) {
      return BackupInsufficientStorage(
        requiredBytes: estimate,
        availableBytes: free,
      );
    }

    final fs = destination.fileSystem;
    final temp = '${destination.path}.part';
    ChunkWriter? sink;
    try {
      await fs.delete(temp);
      sink = await fs.createWrite(temp);
      final result = await _write(
        sink,
        createdAt: createdAt,
        prepared: prepared,
      );
      await sink.close();
      sink = null;
      await fs.rename(temp, destination.path);
      return BackupExported(
        path: destination.path,
        sizeBytes: result.sizeBytes,
        createdAt: createdAt,
        includedSections: [
          'library',
          'progress',
          'settings',
          for (final p in prepared) p.id,
        ],
        skippedSections: skipped,
        itemCount: result.items,
        bookCount: result.books,
        coverCount: result.covers,
      );
    } on _RequiredSectionFailure catch (e) {
      await _discard(sink, fs, temp);
      return BackupFailed(
        BackupFailureKind.requiredSectionFailed,
        '${e.error}',
        sectionId: e.sectionId,
      );
    } on ImportIoException catch (e) {
      await _discard(sink, fs, temp);
      if (e.kind == ImportIoErrorKind.storageFull) {
        return BackupInsufficientStorage(
          requiredBytes: estimate,
          availableBytes: free,
        );
      }
      return BackupFailed(BackupFailureKind.writeFailed, '$e');
    } on Object catch (e) {
      await _discard(sink, fs, temp);
      return BackupFailed(BackupFailureKind.writeFailed, '$e');
    }
  }

  Future<int?> _freeSpace(BackupDestination destination) async {
    try {
      return await destination.freeSpaceBytes?.call();
    } on Object {
      return null; // unknown: rely on the failure while writing
    }
  }

  Future<void> _discard(
    ChunkWriter? sink,
    ImportFileSystem fs,
    String temp,
  ) async {
    try {
      await sink?.close();
    } on Object {
      // The file is removed below either way.
    }
    try {
      await fs.delete(temp);
    } on Object {
      // Nothing more can be done; the caller still gets the typed result.
    }
  }

  Stream<LibraryItem> _walk() async* {
    final stack = <Iterator<LibraryItem>>[
      (await library.listChildren(null)).iterator,
    ];
    while (stack.isNotEmpty) {
      if (!stack.last.moveNext()) {
        stack.removeLast();
        continue;
      }
      final item = stack.last.current;
      yield item;
      if (item is LibraryFolder) {
        stack.add((await library.listChildren(item.id)).iterator);
      }
    }
  }

  /// The cover's relative path when it is valid, else null.
  static String? _validCover(LibraryBook book) {
    final cover = book.coverPath;
    return cover == null ? null : RelativePath.tryParse(cover)?.value;
  }

  Future<int> _estimate(List<PreparedBackupSection> prepared) async {
    var total = _fixedOverheadEstimate;
    for (final p in prepared) {
      total += p.document.length + 512;
      for (final a in p.attachments) {
        total += a.value.length + 256;
      }
    }
    await for (final item in _walk()) {
      total += _bytesPerItemEstimate;
      if (item is LibraryBook) {
        final cover = _validCover(item);
        final path = cover == null ? null : storage.tryResolveStored(cover);
        if (path != null) {
          final info = await sourceFileSystem.stat(path);
          if (info != null && info.isFile) total += info.sizeBytes + 256;
        }
      }
    }
    return total;
  }

  Future<_WriteResult> _write(
    ChunkWriter sink, {
    required DateTime createdAt,
    required List<PreparedBackupSection> prepared,
  }) async {
    final zip = ZipStreamWriter(sink, modified: createdAt, deflater: deflater);
    final manifestSections = <Map<String, Object?>>[];
    final bookIds = <String>[];
    final covers = <(String, String)>[]; // (book id, relative cover path)
    var items = 0;

    Future<void> core(String id, Stream<String> json) async {
      try {
        final e = await zip.addStream(
          'sections/$id.json',
          json.map(utf8.encode),
        );
        manifestSections.add(
          _sectionRecord(id, backupCoreSectionVersion, e, true),
        );
      } on ImportIoException {
        rethrow;
      } on Object catch (e) {
        throw _RequiredSectionFailure(id, e);
      }
    }

    await core('library', _libraryJson(bookIds, covers, (n) => items = n));
    await core('progress', _progressJson(bookIds));
    final excluded = <String>[];
    await core('settings', _settingsJson(excluded));

    for (final p in prepared) {
      final doc = await zip.addBytes('sections/${p.id}.json', p.document);
      final record = _sectionRecord(p.id, p.version, doc, false);
      final attachments = <Map<String, Object?>>[];
      for (final a in p.attachments) {
        final e = await zip.addBytes('sections/${p.id}/${a.key}', a.value);
        attachments.add({'entry': e.name, 'sha256': e.sha256, 'size': e.size});
      }
      record['attachments'] = attachments;
      manifestSections.add(record);
    }

    final coverRecords = <Map<String, Object?>>[];
    final buffer = Uint8List(64 * 1024);
    for (final (bookId, cover) in covers) {
      final path = storage.tryResolveStored(cover);
      if (path == null) continue;
      final ChunkReader reader;
      try {
        reader = await sourceFileSystem.openRead(path);
      } on ImportIoException catch (e) {
        if (e.kind == ImportIoErrorKind.storageFull) rethrow;
        continue; // missing or unreadable cover: the book is still backed up
      }
      try {
        final e = await zip.addStream(
          'covers/$bookId${_extensionOf(cover)}',
          _readAll(reader, buffer),
          compress: false,
        );
        coverRecords.add({
          'bookId': bookId,
          'entry': e.name,
          'sha256': e.sha256,
          'size': e.size,
        });
      } finally {
        await reader.close();
      }
    }

    final manifest = {
      'appVersion': appVersion,
      'coverCount': coverRecords.length,
      'covers': coverRecords,
      'createdAt': createdAt.toIso8601String(),
      'excludedSettings': excluded..sort(),
      'format': backupFormatName,
      'formatVersion': backupFormatVersion,
      'schemaVersion': schemaVersion,
      'sections': manifestSections,
    };
    await zip.addBytes('manifest.json', canonicalJson(manifest));
    await zip.finish();
    return _WriteResult(
      sizeBytes: zip.bytesWritten,
      items: items,
      books: bookIds.length,
      covers: coverRecords.length,
    );
  }

  static String _extensionOf(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot).toLowerCase();
  }

  static Map<String, Object?> _sectionRecord(
    String id,
    int version,
    ZipEntryRecord e,
    bool required,
  ) => {
    'entry': e.name,
    'id': id,
    'required': required,
    'sha256': e.sha256,
    'size': e.size,
    'version': version,
  };

  static Stream<List<int>> _readAll(
    ChunkReader reader,
    Uint8List buffer,
  ) async* {
    while (true) {
      final n = await reader.readInto(buffer, buffer.length);
      if (n == 0) return;
      yield Uint8List.sublistView(buffer, 0, n);
    }
  }

  static const _chunkChars = 32 * 1024;

  Stream<String> _libraryJson(
    List<String> bookIds,
    List<(String, String)> covers,
    void Function(int) setItemCount,
  ) async* {
    var count = 0;
    var buf = StringBuffer('{"items":[');
    var first = true;
    await for (final item in _walk()) {
      count++;
      final Map<String, Object?> json;
      switch (item) {
        case LibraryFolder():
          json = {
            'addedAt': item.addedAt.toUtc().toIso8601String(),
            'id': item.id,
            'kind': 'folder',
            'parentId': item.parentId,
            'sortOrder': item.sortOrder,
            'title': item.title,
          };
        case LibraryBook():
          final details = await library.getBook(item.id);
          final metadata = await library.getMetadata(item.id);
          final cover = _validCover(item);
          bookIds.add(item.id);
          if (cover != null) covers.add((item.id, cover));
          json = {
            'addedAt': item.addedAt.toUtc().toIso8601String(),
            'author': item.author,
            'chapters': [
              for (final c in details?.chapters ?? const <BookChapter>[])
                {
                  'endMs': c.endMs,
                  'id': c.id,
                  'index': c.index,
                  'startMs': c.startMs,
                  'title': c.title,
                },
            ],
            'contentHash': item.contentHash,
            'coverPath': cover,
            'details': ?_detailsJson(metadata),
            'files': [
              for (final f in details?.files ?? const <BookFile>[])
                _fileJson(f),
            ],
            'id': item.id,
            'kind': 'book',
            'parentId': item.parentId,
            'sortOrder': item.sortOrder,
            'sourceId': item.sourceId,
            'sourceUrl': item.sourceUrl,
            'title': item.title,
          };
      }
      if (!first) buf.write(',');
      first = false;
      buf.write(canonicalJsonString(json));
      if (buf.length >= _chunkChars) {
        yield buf.toString();
        buf = StringBuffer();
      }
    }
    setItemCount(count);
    buf.write(']}');
    yield buf.toString();
  }

  /// The details of a book with their sources (an optional key, same format
  /// version), or null when there are none. Author and cover have their value
  /// in the book itself, and an edit of theirs is a setting, so they are here
  /// only to name the file or plugin they are from.
  static Map<String, Object?>? _detailsJson(BookMetadata? metadata) {
    if (metadata == null) return null;
    final json = <String, Object?>{};
    for (final field in MissingDetail.values) {
      final BookDetail(:value, :source) = metadata[field];
      if (source == null) continue;
      final inBook =
          field == MissingDetail.author || field == MissingDetail.cover;
      if (inBook && source.origin == DetailOrigin.user) continue;
      json[field.name] = {
        'origin': source.origin.name,
        'pluginId': ?source.pluginId,
        if (!inBook)
          'value': ?switch (value) {
            BookSeries(:final name, :final number) => {
              'name': name,
              'number': ?number,
            },
            _ => value,
          },
      };
    }
    return json.isEmpty ? null : json;
  }

  /// One part of a book. A linked part also carries its reference (optional
  /// keys, same format version); a copied part has exactly the base keys.
  static Map<String, Object?> _fileJson(BookFile f) {
    final link = f.link;
    return {
      'durationMs': f.durationMs,
      'id': f.id,
      'index': f.index,
      'relativePath': f.relativePath,
      'sizeBytes': f.sizeBytes,
      if (link != null) ...{
        'displayName': link.displayName,
        'documentUri': link.documentUri,
        'grantUri': link.grantUri,
        'modifiedAtMs': link.modifiedAt.toUtc().millisecondsSinceEpoch,
      },
    };
  }

  /// The progress of each book. What was played (`played`, pairs of start and
  /// end) and the answer about earlier listening (`heardBefore`) are optional
  /// keys, same format version.
  Stream<String> _progressJson(List<String> bookIds) async* {
    var buf = StringBuffer('{"progress":[');
    var first = true;
    for (final id in bookIds) {
      final p = await progress.getProgress(id);
      if (p == null) continue;
      final played = await progress.playedSpans(id);
      if (!first) buf.write(',');
      first = false;
      buf.write(
        canonicalJsonString({
          'bookId': p.bookId,
          'finished': p.finished,
          'heardBefore': ?await progress.heardBefore(id),
          'lastPauseAt': p.lastPauseAt?.toUtc().toIso8601String(),
          'lastPlayedAt': p.lastPlayedAt?.toUtc().toIso8601String(),
          if (played.isNotEmpty)
            'played': [
              for (final s in played) [s.startMs, s.endMs],
            ],
          'positionBeforeFinishMs': p.positionBeforeFinishMs,
          'positionMs': p.positionMs,
          'speed': p.speed,
        }),
      );
      if (buf.length >= _chunkChars) {
        yield buf.toString();
        buf = StringBuffer();
      }
    }
    buf.write(']}');
    yield buf.toString();
  }

  Stream<String> _settingsJson(List<String> excluded) async* {
    final all = await settings.readAll();
    final kept = <String, String>{};
    for (final e in all.entries) {
      if (isBackupSettingExcluded(
        e.key,
        e.value,
        storageRootPath: storage.root.path,
      )) {
        excluded.add(e.key);
      } else {
        kept[e.key] = e.value;
      }
    }
    yield canonicalJsonString({'settings': kept});
  }
}

final class _WriteResult {
  const _WriteResult({
    required this.sizeBytes,
    required this.items,
    required this.books,
    required this.covers,
  });
  final int sizeBytes;
  final int items;
  final int books;
  final int covers;
}

final class _RequiredSectionFailure implements Exception {
  const _RequiredSectionFailure(this.sectionId, this.error);
  final String sectionId;
  final Object error;
}
