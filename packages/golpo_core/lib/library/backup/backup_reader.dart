/// Reading and checking a backup archive before anything is restored
/// (task 1.12).
///
/// The archive is the one `BackupExporter` writes (format version 1). It is
/// read through the zip reader the zip import uses (`zip_archive.dart`):
/// the central directory with its limits, local headers checked against it,
/// stored or deflated entries inflated in bounded slices and checked against
/// their CRC and declared size. Only entries the manifest names are read,
/// each into memory: a backup is small JSON plus small cover images, so the
/// limits in [BackupImportLimits] are tight.
///
/// Every problem with the file is a [BackupRefusal]: not a Golpo backup
/// (wrong format marker, corrupt archive or JSON, a hash that does not match
/// the manifest, an unsafe entry name, a limit passed), made by a newer
/// format version, or unreadable. Nothing here writes.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../src/summaries/played_audio.dart';
import '../book_metadata.dart';
import '../db/book_detail_rows.dart';
import '../import/import_file_system.dart';
import '../import/zip_archive.dart';
import '../import/zip_import.dart'
    show ZipInflater, ZipInflaterFactory, zipInflateSliceSize, zipReadChunkSize;
import '../models.dart';
import '../progress_store.dart';
import '../relative_path.dart';
import 'backup_exporter.dart';
import 'backup_section.dart';
import 'zip_stream_writer.dart' show zipCrc32Update;

/// The oldest backup format version this app restores. Format version 1 is
/// the only one so far; a later format raises [backupFormatVersion] and
/// keeps reading this one.
const int oldestSupportedBackupFormatVersion = 1;

/// What the user is told when the file is not a backup Golpo can read.
const String backupNotGolpoMessage = 'This file is not a Golpo backup.';

/// What the user is told when the backup was made by a newer format version.
const String backupNewerVersionMessage =
    'This backup was made by a newer version of Golpo. Update Golpo to '
    'restore it.';

/// What the user is told when the file could not be read at all.
const String backupUnreadableMessage = 'The backup file could not be read.';

/// Bounds that keep a hostile file from running away. A backup holds JSON
/// and cover images, never audio, so they are far below the zip import's.
final class BackupImportLimits {
  const BackupImportLimits({
    this.maxArchiveBytes = 1024 * 1024 * 1024,
    this.maxEntries = 20000,
    this.maxCentralDirectoryBytes = 4 * 1024 * 1024,
    this.maxManifestBytes = 4 * 1024 * 1024,
    this.maxSectionBytes = 64 * 1024 * 1024,
    this.maxCoverBytes = 4 * 1024 * 1024,
    this.maxTotalBytes = 512 * 1024 * 1024,
    this.maxCompressionRatio = 100,
    this.ratioFloorBytes = 1024 * 1024,
  });

  /// Largest backup file accepted.
  final int maxArchiveBytes;

  /// Most entries the central directory may list (a library of 5,000 books
  /// with a cover each, the sections and their attachments fit).
  final int maxEntries;

  /// Largest central directory read into memory.
  final int maxCentralDirectoryBytes;

  /// Largest `manifest.json`.
  final int maxManifestBytes;

  /// Largest section document or attachment (a library of 5,000 books is
  /// about 8 MB of JSON).
  final int maxSectionBytes;

  /// Largest cover image.
  final int maxCoverBytes;

  /// Largest sum of every entry the manifest names.
  final int maxTotalBytes;

  /// Largest uncompressed-to-compressed ratio of an entry larger than
  /// [ratioFloorBytes] (JSON compresses about ten times; a zip bomb a
  /// thousand).
  final int maxCompressionRatio;

  /// Entries up to this size are not ratio-checked.
  final int ratioFloorBytes;
}

/// Why a backup file is refused.
enum BackupRefusalKind {
  /// Not a Golpo backup, or a damaged one: [backupNotGolpoMessage].
  notABackup,

  /// Made by a newer backup format version: [backupNewerVersionMessage].
  newerVersion,

  /// The file could not be opened or read: [backupUnreadableMessage].
  unreadable,
}

/// A backup file that cannot be restored. Nothing was changed.
final class BackupRefusal implements Exception {
  const BackupRefusal(this.kind, this.detail, {this.foundFormatVersion});

  /// Why.
  final BackupRefusalKind kind;

  /// Detail for logs (English, not shown to the user).
  final String detail;

  /// The format version the file declares, when it got that far.
  final int? foundFormatVersion;

  /// The sentence shown to the user.
  String get message => switch (kind) {
    BackupRefusalKind.notABackup => backupNotGolpoMessage,
    BackupRefusalKind.newerVersion => backupNewerVersionMessage,
    BackupRefusalKind.unreadable => backupUnreadableMessage,
  };

  @override
  String toString() => 'BackupRefusal(${kind.name}): $detail';
}

/// One section listed in the manifest.
final class BackupManifestSection {
  const BackupManifestSection({
    required this.id,
    required this.version,
    required this.entry,
    required this.sha256,
    required this.size,
    required this.required,
    this.attachments = const [],
  });

  final String id;
  final int version;
  final String entry;
  final String sha256;
  final int size;

  /// Core sections are required; optional sections may be skipped.
  final bool required;

  /// The section's attachments.
  final List<BackupManifestEntry> attachments;
}

/// One archive entry the manifest names, with its hash.
final class BackupManifestEntry {
  const BackupManifestEntry({
    required this.entry,
    required this.sha256,
    required this.size,
  });

  final String entry;
  final String sha256;
  final int size;
}

/// The manifest of a backup.
final class BackupManifest {
  const BackupManifest({
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.createdAt,
    required this.sections,
    required this.covers,
  });

  final int formatVersion;
  final int? schemaVersion;
  final String? appVersion;
  final DateTime? createdAt;

  /// Every section, core first in file order.
  final List<BackupManifestSection> sections;

  /// Cover entries by book id.
  final Map<String, BackupManifestEntry> covers;

  /// The optional (not core) sections.
  List<BackupManifestSection> get optionalSections => [
    for (final s in sections)
      if (!reservedBackupSectionIds.contains(s.id)) s,
  ];
}

/// A book or folder of the backup's library section, in file order (a
/// folder always comes before what it holds).
sealed class BackupItemRecord {
  const BackupItemRecord({
    required this.id,
    required this.parentId,
    required this.title,
    required this.addedAt,
  });

  final String id;
  final String? parentId;
  final String title;
  final DateTime addedAt;
}

/// A folder of the backup.
final class BackupFolderRecord extends BackupItemRecord {
  const BackupFolderRecord({
    required super.id,
    required super.parentId,
    required super.title,
    required super.addedAt,
  });
}

/// A book of the backup with its parts and chapters.
final class BackupBookRecord extends BackupItemRecord {
  const BackupBookRecord({
    required super.id,
    required super.parentId,
    required super.title,
    required super.addedAt,
    required this.author,
    required this.coverPath,
    required this.sourceId,
    required this.sourceUrl,
    required this.contentHash,
    required this.files,
    required this.chapters,
    this.details = const [],
  });

  final String? author;

  /// Cover path relative to the storage root, or null (also when the stored
  /// value was not a safe relative path).
  final String? coverPath;
  final String? sourceId;
  final String? sourceUrl;
  final String? contentHash;

  /// Parts in play order (`index` 0..n-1).
  final List<BookFile> files;

  /// Chapters in order.
  final List<BookChapter> chapters;

  /// The details with their sources; empty in a backup made before schema
  /// version 10.
  final List<StoredBookDetail> details;
}

/// A backup whose manifest and core sections were read and checked. Optional
/// sections and covers are read on demand. [close] releases the file.
final class BackupArchive {
  BackupArchive._(
    this._reader,
    this._entries,
    this._centralDirectoryOffset,
    this._limits,
    this._inflater, {
    required this.manifest,
    required this.items,
    required this.progress,
    required this.played,
    required this.heardBefore,
    required this.settings,
  });

  final ChunkReader _reader;
  final Map<String, ZipCentralEntry> _entries;
  final int _centralDirectoryOffset;
  final BackupImportLimits _limits;
  final ZipInflaterFactory? _inflater;

  /// The manifest.
  final BackupManifest manifest;

  /// Books and folders in file order.
  final List<BackupItemRecord> items;

  /// Progress by book id.
  final Map<String, BookProgress> progress;

  /// What was played, by book id; empty in a backup made before schema
  /// version 11.
  final Map<String, List<PlayedSpan>> played;

  /// The answers about earlier listening, by book id.
  final Map<String, bool> heardBefore;

  /// Settings by key.
  final Map<String, String> settings;

  /// The books of [items].
  Iterable<BackupBookRecord> get books => items.whereType<BackupBookRecord>();

  /// Reads and checks the optional [section]. Throws [BackupRefusal] when
  /// its entries are missing or do not match the manifest.
  Future<BackupSectionImport> readSection(BackupManifestSection section) async {
    final json = _decodeJson(
      await _read(section.entry, section.sha256, section.size, _sectionLimit),
      section.entry,
    );
    final attachments = <String, Uint8List>{};
    final prefix = 'sections/${section.id}/';
    for (final a in section.attachments) {
      attachments[a.entry.substring(prefix.length)] = await _read(
        a.entry,
        a.sha256,
        a.size,
        _sectionLimit,
      );
    }
    return BackupSectionImport(
      id: section.id,
      version: section.version,
      json: json,
      attachments: attachments,
    );
  }

  /// The cover image of [bookId] after its hash was checked, or null when
  /// the backup holds none. Throws [BackupRefusal] for a damaged one.
  Future<Uint8List?> readCover(String bookId) async {
    final cover = manifest.covers[bookId];
    if (cover == null) return null;
    return _read(cover.entry, cover.sha256, cover.size, _limits.maxCoverBytes);
  }

  /// Releases the file. Closing twice is harmless.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _reader.close();
  }

  bool _closed = false;

  int get _sectionLimit => _limits.maxSectionBytes;

  Future<Uint8List> _read(
    String name,
    String sha256Hex,
    int size,
    int limit,
  ) async {
    final entry = _entries[name];
    if (entry == null) {
      throw _notABackup('The manifest names "$name", which is missing.');
    }
    if (entry.uncompressedSize != size) {
      throw _notABackup('"$name" does not have the size the manifest lists.');
    }
    final bytes = await _readEntry(
      _reader,
      entry,
      _centralDirectoryOffset,
      limit,
      _limits,
      _inflater,
    );
    if (sha256.convert(bytes).toString() != sha256Hex) {
      throw _notABackup('"$name" does not match its hash in the manifest.');
    }
    return bytes;
  }
}

BackupRefusal _notABackup(String detail) =>
    BackupRefusal(BackupRefusalKind.notABackup, detail);

BackupRefusal _newer(String detail, int? version) => BackupRefusal(
  BackupRefusalKind.newerVersion,
  detail,
  foundFormatVersion: version,
);

/// Opens the backup at [path] on [fileSystem] and reads its manifest and
/// core sections. Throws [BackupRefusal]; on success the caller closes the
/// returned archive. [inflater] is needed for deflated entries (the app
/// passes `createIoZipInflater`); without it such a backup is refused.
Future<BackupArchive> openBackup(
  ImportFileSystem fileSystem,
  String path, {
  BackupImportLimits limits = const BackupImportLimits(),
  ZipInflaterFactory? inflater,
}) async {
  final ImportEntryInfo? info;
  final ChunkReader reader;
  try {
    info = await fileSystem.stat(path);
    if (info == null || !info.isFile) {
      throw BackupRefusal(
        BackupRefusalKind.unreadable,
        'There is no file at $path.',
      );
    }
    reader = await fileSystem.openRead(path);
  } on ImportIoException catch (e) {
    throw BackupRefusal(BackupRefusalKind.unreadable, '$e');
  }
  try {
    if (info.sizeBytes > limits.maxArchiveBytes) {
      throw _notABackup('The file is larger than a backup can be.');
    }
    return await _open(reader, info.sizeBytes, limits, inflater);
  } on Object catch (e) {
    await reader.close();
    if (e is BackupRefusal) rethrow;
    if (e is ZipArchiveException) throw _notABackup('$e');
    if (e is ImportIoException) {
      throw BackupRefusal(BackupRefusalKind.unreadable, '$e');
    }
    rethrow;
  }
}

Future<BackupArchive> _open(
  ChunkReader reader,
  int length,
  BackupImportLimits limits,
  ZipInflaterFactory? inflater,
) async {
  final directory = await readZipDirectory(
    reader,
    length,
    limits: ZipImportLimits(
      maxEntries: limits.maxEntries,
      maxCentralDirectoryBytes: limits.maxCentralDirectoryBytes,
    ),
  );
  final entries = <String, ZipCentralEntry>{};
  for (final e in directory.entries) {
    final name = e.name;
    if (name == null || !_isSafeName(name)) {
      throw _notABackup('The archive holds an unsafe name "${e.displayName}".');
    }
    if (entries.containsKey(name)) {
      throw _notABackup('The archive holds "$name" twice.');
    }
    entries[name] = e;
  }

  Future<Object?> readJson(String name, int limit, {String? sha, int? size}) {
    final entry = entries[name];
    if (entry == null) throw _notABackup('The archive has no $name.');
    if (size != null && entry.uncompressedSize != size) {
      throw _notABackup('"$name" does not have the size the manifest lists.');
    }
    return _readEntry(
      reader,
      entry,
      directory.centralDirectoryOffset,
      limit,
      limits,
      inflater,
    ).then((bytes) {
      if (sha != null && sha256.convert(bytes).toString() != sha) {
        throw _notABackup('"$name" does not match its hash in the manifest.');
      }
      return _decodeJson(bytes, name);
    });
  }

  final manifest = _parseManifest(
    await readJson('manifest.json', limits.maxManifestBytes),
    entries,
    limits,
  );
  // Every entry the manifest names is checked before any is read, so a
  // hostile optional section or cover refuses the whole file.
  for (final section in manifest.sections) {
    _checkEntry(entries[section.entry]!, limits.maxSectionBytes, limits);
    for (final a in section.attachments) {
      _checkEntry(entries[a.entry]!, limits.maxSectionBytes, limits);
    }
  }
  for (final cover in manifest.covers.values) {
    _checkEntry(entries[cover.entry]!, limits.maxCoverBytes, limits);
  }
  BackupManifestSection core(String id) =>
      manifest.sections.firstWhere((s) => s.id == id);
  Future<Object?> readCore(String id) {
    final s = core(id);
    return readJson(
      s.entry,
      limits.maxSectionBytes,
      sha: s.sha256,
      size: s.size,
    );
  }

  final items = _parseLibrary(await readCore('library'));
  final bookIds = {for (final b in items.whereType<BackupBookRecord>()) b.id};
  final progressJson = await readCore('progress');
  final progress = _parseProgress(progressJson, bookIds);
  final (:played, :heardBefore) = _parseListening(progressJson, bookIds);
  final settings = _parseSettings(await readCore('settings'));
  return BackupArchive._(
    reader,
    entries,
    directory.centralDirectoryOffset,
    limits,
    inflater,
    manifest: manifest,
    items: items,
    progress: progress,
    played: played,
    heardBefore: heardBefore,
    settings: settings,
  );
}

/// A name a backup can hold: a safe relative path, a folder entry's
/// trailing `/` allowed. The reader never writes an entry by its name, but a
/// file with a traversal name was not made by Golpo.
bool _isSafeName(String name) {
  final path = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
  return RelativePath.tryParse(path)?.value == path;
}

Object? _decodeJson(Uint8List bytes, String name) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw _notABackup('"$name" is not valid JSON: ${e.message}');
  }
}

/// Refuses [entry] when it cannot be read within [limit] and [limits]:
/// a folder, encrypted, an unknown method, inconsistent sizes, too large or
/// compressed suspiciously well (a zip bomb).
void _checkEntry(ZipCentralEntry entry, int limit, BackupImportLimits limits) {
  final name = entry.displayName;
  if (entry.isDirectory) throw _notABackup('"$name" is a folder.');
  if (entry.isEncrypted) throw _notABackup('"$name" is password protected.');
  if (entry.method != 0 && entry.method != 8) {
    throw _notABackup('"$name" uses compression method ${entry.method}.');
  }
  if (entry.method == 0 && entry.compressedSize != entry.uncompressedSize) {
    throw _notABackup('"$name" is stored but its sizes differ.');
  }
  if (entry.uncompressedSize > limit) {
    throw _notABackup('"$name" is larger than $limit bytes.');
  }
  if (entry.uncompressedSize > limits.ratioFloorBytes &&
      entry.uncompressedSize >
          entry.compressedSize * limits.maxCompressionRatio) {
    throw _notABackup(
      '"$name" expands more than ${limits.maxCompressionRatio} times.',
    );
  }
}

/// Reads [entry] whole into memory, at most [limit] bytes.
Future<Uint8List> _readEntry(
  ChunkReader reader,
  ZipCentralEntry entry,
  int centralDirectoryOffset,
  int limit,
  BackupImportLimits limits,
  ZipInflaterFactory? inflaterFactory,
) async {
  final name = entry.displayName;
  _checkEntry(entry, limit, limits);
  final ZipInflater? inflater;
  if (entry.method == 8) {
    if (inflaterFactory == null) {
      throw _notABackup('"$name" is compressed and no inflater is available.');
    }
    inflater = inflaterFactory();
  } else {
    inflater = null;
  }
  final range = await locateZipData(reader, entry, centralDirectoryOffset);
  final out = BytesBuilder(copy: true);
  var crc = 0;
  void emit(Uint8List bytes) {
    if (bytes.isEmpty) return;
    if (out.length + bytes.length > entry.uncompressedSize) {
      throw _notABackup('"$name" is larger than it declares.');
    }
    crc = zipCrc32Update(crc, bytes);
    out.add(bytes);
  }

  Uint8List inflate(Uint8List Function() step) {
    try {
      return step();
    } on Object {
      throw _notABackup('"$name" has corrupt compressed data.');
    }
  }

  final buffer = Uint8List(zipReadChunkSize);
  await reader.setPosition(range.start);
  var remaining = range.end - range.start;
  while (remaining > 0) {
    final want = math.min(remaining, buffer.length);
    var got = 0;
    while (got < want) {
      final view = Uint8List.sublistView(buffer, got, want);
      final n = await reader.readInto(view, view.length);
      if (n == 0) throw _notABackup('"$name" is cut off.');
      got += n;
    }
    remaining -= want;
    if (inflater == null) {
      emit(Uint8List.sublistView(buffer, 0, want));
    } else {
      final active = inflater;
      for (var s = 0; s < want; s += zipInflateSliceSize) {
        final slice = Uint8List.sublistView(
          buffer,
          s,
          math.min(want, s + zipInflateSliceSize),
        );
        emit(inflate(() => active.add(slice)));
      }
    }
  }
  if (inflater != null) emit(inflate(inflater.finish));
  if (out.length != entry.uncompressedSize || crc != entry.crc32) {
    throw _notABackup('"$name" does not match its checksum.');
  }
  return out.takeBytes();
}

// ---------------------------------------------------------------------------
// JSON shape checks. Any mismatch refuses the file as not a backup.

Map<String, Object?> _map(Object? v, String what) {
  if (v is Map<String, Object?>) return v;
  throw _notABackup('$what is not an object.');
}

List<Object?> _list(Object? v, String what) {
  if (v is List<Object?>) return v;
  throw _notABackup('$what is not a list.');
}

String _string(Map<String, Object?> m, String key, String what) {
  final v = m[key];
  if (v is String) return v;
  throw _notABackup('$what has no text "$key".');
}

String? _optString(Map<String, Object?> m, String key, String what) {
  final v = m[key];
  if (v == null || v is String) return v as String?;
  throw _notABackup('$what has a "$key" that is not text.');
}

int _int(Map<String, Object?> m, String key, String what, {int min = 0}) {
  final v = m[key];
  if (v is int && v >= min) return v;
  throw _notABackup('$what has no whole number "$key" of at least $min.');
}

int? _optInt(Map<String, Object?> m, String key, String what) {
  final v = m[key];
  if (v == null) return null;
  if (v is int && v >= 0) return v;
  throw _notABackup('$what has a "$key" that is not a whole number.');
}

DateTime _date(Map<String, Object?> m, String key, String what) {
  final v = _optDate(m, key, what);
  if (v != null) return v;
  throw _notABackup('$what has no time "$key".');
}

DateTime? _optDate(Map<String, Object?> m, String key, String what) {
  final v = _optString(m, key, what);
  if (v == null) return null;
  final parsed = DateTime.tryParse(v);
  if (parsed == null) throw _notABackup('$what has a bad time "$key".');
  return parsed;
}

final _sha256Hex = RegExp(r'^[0-9a-f]{64}$');
final _sectionIdPattern = RegExp(r'^[a-z][A-Za-z0-9_-]{0,63}$');

BackupManifestEntry _manifestEntry(
  Map<String, Object?> m,
  String what,
  Map<String, ZipCentralEntry> entries,
) {
  final entry = _string(m, 'entry', what);
  final sha = _string(m, 'sha256', what);
  final size = _int(m, 'size', what);
  if (!_sha256Hex.hasMatch(sha)) throw _notABackup('$what has a bad hash.');
  if (!entries.containsKey(entry)) {
    throw _notABackup('$what names "$entry", which is missing.');
  }
  return BackupManifestEntry(entry: entry, sha256: sha, size: size);
}

BackupManifest _parseManifest(
  Object? json,
  Map<String, ZipCentralEntry> entries,
  BackupImportLimits limits,
) {
  final m = _map(json, 'The manifest');
  if (m['format'] != backupFormatName) {
    throw _notABackup('The manifest is not a $backupFormatName manifest.');
  }
  final version = m['formatVersion'];
  if (version is! int) throw _notABackup('The format version is missing.');
  if (version > backupFormatVersion) {
    throw _newer(
      'Format version $version is newer than $backupFormatVersion.',
      version,
    );
  }
  if (version < oldestSupportedBackupFormatVersion) {
    throw BackupRefusal(
      BackupRefusalKind.notABackup,
      'Format version $version is not a known version.',
      foundFormatVersion: version,
    );
  }

  final sections = <BackupManifestSection>[];
  final ids = <String>{};
  var total = 0;
  for (final raw in _list(m['sections'], 'The section list')) {
    final s = _map(raw, 'A section');
    final id = _string(s, 'id', 'A section');
    final what = 'Section "$id"';
    if (!_sectionIdPattern.hasMatch(id) && id != 'manifest') {
      throw _notABackup('$what has an invalid id.');
    }
    if (!ids.add(id)) throw _notABackup('$what is listed twice.');
    final sectionVersion = _int(s, 'version', what, min: 1);
    final required = s['required'];
    if (required is! bool) throw _notABackup('$what has no "required" flag.');
    final file = _manifestEntry(s, what, entries);
    if (file.entry != 'sections/$id.json') {
      throw _notABackup('$what is stored under "${file.entry}".');
    }
    total += file.size;
    final attachments = <BackupManifestEntry>[];
    for (final a in _list(s['attachments'] ?? const <Object?>[], what)) {
      final att = _manifestEntry(_map(a, '$what attachment'), what, entries);
      if (!att.entry.startsWith('sections/$id/')) {
        throw _notABackup('$what has an attachment outside its folder.');
      }
      total += att.size;
      attachments.add(att);
    }
    final core = reservedBackupSectionIds.contains(id);
    if (core && id == 'manifest') {
      throw _notABackup('"manifest" is not a section.');
    }
    if (core && !required) throw _notABackup('$what must be required.');
    if (core && sectionVersion > backupCoreSectionVersion) {
      throw _newer(
        '$what has version $sectionVersion, newer than '
        '$backupCoreSectionVersion.',
        version,
      );
    }
    if (!core && required) {
      // A section the backup needs restored but this app does not know:
      // only a newer app writes one.
      throw _newer('$what is required and unknown to this version.', version);
    }
    sections.add(
      BackupManifestSection(
        id: id,
        version: sectionVersion,
        entry: file.entry,
        sha256: file.sha256,
        size: file.size,
        required: required,
        attachments: attachments,
      ),
    );
  }
  for (final id in const ['library', 'progress', 'settings']) {
    if (!ids.contains(id)) throw _notABackup('The "$id" section is missing.');
  }

  final covers = <String, BackupManifestEntry>{};
  for (final raw in _list(m['covers'] ?? const <Object?>[], 'The covers')) {
    final c = _map(raw, 'A cover');
    final bookId = _string(c, 'bookId', 'A cover');
    final file = _manifestEntry(c, 'The cover of $bookId', entries);
    final name = file.entry;
    if (!name.startsWith('covers/$bookId') ||
        name.substring('covers/'.length).contains('/')) {
      throw _notABackup('The cover of $bookId is stored under "$name".');
    }
    if (covers.containsKey(bookId)) {
      throw _notABackup('The cover of $bookId is listed twice.');
    }
    total += file.size;
    covers[bookId] = file;
  }
  if (total > limits.maxTotalBytes) {
    throw _notABackup('The backup holds more than ${limits.maxTotalBytes} B.');
  }

  final schema = m['schemaVersion'];
  final app = m['appVersion'];
  final created = m['createdAt'];
  return BackupManifest(
    formatVersion: version,
    schemaVersion: schema is int ? schema : null,
    appVersion: app is String ? app : null,
    createdAt: created is String ? DateTime.tryParse(created) : null,
    sections: sections,
    covers: covers,
  );
}

List<BackupItemRecord> _parseLibrary(Object? json) {
  final m = _map(json, 'The library section');
  final items = <BackupItemRecord>[];
  final ids = <String>{};
  final folders = <String>{};
  for (final raw in _list(m['items'], 'The library items')) {
    final i = _map(raw, 'A library item');
    final id = _string(i, 'id', 'A library item');
    final what = 'Item "$id"';
    if (id.isEmpty || id.length > 128) throw _notABackup('$what has a bad id.');
    if (!ids.add(id)) throw _notABackup('$what is listed twice.');
    final parentId = _optString(i, 'parentId', what);
    if (parentId != null && !folders.contains(parentId)) {
      throw _notABackup('$what is in "$parentId", which is not a folder.');
    }
    final title = _string(i, 'title', what).trim();
    if (title.isEmpty) throw _notABackup('$what has an empty title.');
    final addedAt = _date(i, 'addedAt', what);
    switch (i['kind']) {
      case 'folder':
        folders.add(id);
        items.add(
          BackupFolderRecord(
            id: id,
            parentId: parentId,
            title: title,
            addedAt: addedAt,
          ),
        );
      case 'book':
        items.add(_parseBook(i, id, parentId, title, addedAt));
      default:
        throw _notABackup('$what is neither a book nor a folder.');
    }
  }
  return items;
}

BackupBookRecord _parseBook(
  Map<String, Object?> b,
  String id,
  String? parentId,
  String title,
  DateTime addedAt,
) {
  final what = 'Book "$id"';
  final files = <BookFile>[];
  for (final raw in _list(b['files'] ?? const <Object?>[], '$what files')) {
    final f = _map(raw, '$what part');
    final relativePath = _string(f, 'relativePath', '$what part');
    if (RelativePath.tryParse(relativePath)?.value != relativePath) {
      throw _notABackup('$what has an unsafe part path.');
    }
    final documentUri = _optString(f, 'documentUri', '$what part');
    files.add(
      BookFile(
        id: _string(f, 'id', '$what part'),
        index: _int(f, 'index', '$what part'),
        relativePath: relativePath,
        durationMs: _int(f, 'durationMs', '$what part'),
        sizeBytes: _int(f, 'sizeBytes', '$what part'),
        link: documentUri == null
            ? null
            : LinkedLocation(
                documentUri: documentUri,
                grantUri: _string(f, 'grantUri', '$what part'),
                displayName: _string(f, 'displayName', '$what part'),
                modifiedAt: DateTime.fromMillisecondsSinceEpoch(
                  _int(f, 'modifiedAtMs', '$what part'),
                  isUtc: true,
                ),
              ),
      ),
    );
  }
  files.sort((a, b) => a.index.compareTo(b.index));
  for (var k = 0; k < files.length; k++) {
    if (files[k].index != k) throw _notABackup('$what has a gap in its parts.');
  }
  final chapters = <BookChapter>[];
  for (final raw in _list(b['chapters'] ?? const <Object?>[], what)) {
    final c = _map(raw, '$what chapter');
    chapters.add(
      BookChapter(
        id: _string(c, 'id', '$what chapter'),
        index: _int(c, 'index', '$what chapter'),
        title: _string(c, 'title', '$what chapter'),
        startMs: _int(c, 'startMs', '$what chapter'),
        endMs: _int(c, 'endMs', '$what chapter'),
      ),
    );
  }
  chapters.sort((a, b) => a.index.compareTo(b.index));
  final author = _optString(b, 'author', what);
  final rawCover = _optString(b, 'coverPath', what);
  final cover = rawCover == null
      ? null
      : RelativePath.tryParse(rawCover)?.value;
  return BackupBookRecord(
    id: id,
    parentId: parentId,
    title: title,
    addedAt: addedAt,
    author: author,
    coverPath: cover,
    sourceId: _optString(b, 'sourceId', what),
    sourceUrl: _optString(b, 'sourceUrl', what),
    contentHash: _optString(b, 'contentHash', what),
    files: files,
    chapters: chapters,
    details: _parseDetails(b['details'], what, author: author, cover: cover),
  );
}

/// The details of a book, cleaned and bounded like a plugin's. One this
/// version does not know or cannot read is left out: it is not worth refusing
/// the backup for.
List<StoredBookDetail> _parseDetails(
  Object? json,
  String what, {
  required String? author,
  required String? cover,
}) {
  if (json == null) return const [];
  final m = _map(json, '$what details');
  final details = <StoredBookDetail>[];
  for (final field in MissingDetail.values) {
    final d = m[field.name];
    if (d is! Map<String, Object?>) continue;
    final source = detailSourceOf(d['origin'], d['pluginId']);
    if (source == null) continue;
    final value = d['value'];
    final inBook = switch (field) {
      MissingDetail.author => author,
      MissingDetail.cover => cover,
      _ => null,
    };
    if (field == MissingDetail.author || field == MissingDetail.cover) {
      if (inBook == null || source.origin == DetailOrigin.user) continue;
      details.add(StoredBookDetail(field, inBook, source));
      continue;
    }
    final text = encodeDetail(field, switch (value) {
      {'name': final String name} when field == MissingDetail.series =>
        BookSeries(name, switch (value['number']) {
          final String number => number,
          _ => null,
        }),
      _ => value,
    }, lenient: true).text;
    final cleared = value == null && source.origin == DetailOrigin.user;
    if (text == null && !cleared) continue;
    details.add(StoredBookDetail(field, text, source));
  }
  return details;
}

Map<String, BookProgress> _parseProgress(Object? json, Set<String> bookIds) {
  final m = _map(json, 'The progress section');
  final out = <String, BookProgress>{};
  for (final raw in _list(m['progress'], 'The progress list')) {
    final p = _map(raw, 'A progress entry');
    final bookId = _string(p, 'bookId', 'A progress entry');
    final what = 'The progress of "$bookId"';
    final finished = p['finished'];
    if (finished is! bool) throw _notABackup('$what has no finished flag.');
    final speed = p['speed'];
    if (speed != null && (speed is! num || !speed.isFinite || speed <= 0)) {
      throw _notABackup('$what has a bad speed.');
    }
    final progress = BookProgress(
      bookId: bookId,
      positionMs: _int(p, 'positionMs', what),
      finished: finished,
      positionBeforeFinishMs: _optInt(p, 'positionBeforeFinishMs', what),
      lastPauseAt: _optDate(p, 'lastPauseAt', what),
      lastPlayedAt: _optDate(p, 'lastPlayedAt', what),
      speed: (speed as num?)?.toDouble(),
    );
    // Progress of a book the backup does not hold belongs to nothing.
    if (bookIds.contains(bookId)) out[bookId] = progress;
  }
  return out;
}

/// What was played and the answers about earlier listening, from the progress
/// section that [_parseProgress] has checked. A stretch that cannot be read is
/// left out: too little counts as heard then, which spoils nothing.
({Map<String, List<PlayedSpan>> played, Map<String, bool> heardBefore})
_parseListening(Object? json, Set<String> bookIds) {
  final played = <String, List<PlayedSpan>>{};
  final heardBefore = <String, bool>{};
  final m = _map(json, 'The progress section');
  for (final raw in _list(m['progress'], 'The progress list')) {
    final p = _map(raw, 'A progress entry');
    final bookId = _string(p, 'bookId', 'A progress entry');
    if (!bookIds.contains(bookId)) continue;
    if (p['heardBefore'] case final bool heard) heardBefore[bookId] = heard;
    if (p['played'] case final List<Object?> spans) {
      played[bookId] = joinPlayed([
        for (final s in spans)
          if (s case [final int start, final int end]) PlayedSpan(start, end),
      ]);
    }
  }
  return (played: played, heardBefore: heardBefore);
}

Map<String, String> _parseSettings(Object? json) {
  final m = _map(json, 'The settings section');
  final settings = _map(m['settings'], 'The settings');
  final out = <String, String>{};
  for (final MapEntry(:key, :value) in settings.entries) {
    if (value is! String) throw _notABackup('Setting "$key" is not text.');
    out[key] = value;
  }
  return out;
}
