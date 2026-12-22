/// The registry through which features add optional sections to a backup.
library;

import 'dart:typed_data';

import '../../src/plugins/canonical_json.dart';
import '../db/library_database.dart';
import '../relative_path.dart';

/// Ids of the sections the library itself writes. Optional sections cannot
/// use them (nor `manifest`).
const Set<String> reservedBackupSectionIds = {
  'library',
  'manifest',
  'progress',
  'settings',
};

final _sectionId = RegExp(r'^[a-z][A-Za-z0-9_-]{0,63}$');

/// Facts a section may use while exporting.
final class BackupExportContext {
  const BackupExportContext({
    required this.createdAt,
    required this.formatVersion,
  });

  /// When the export started, from the injected clock.
  final DateTime createdAt;

  /// The backup format version being written.
  final int formatVersion;
}

/// What an optional section contributes: one JSON document and optional
/// binary files. Everything is held in memory, so optional sections are meant
/// to be small (bookmarks, playback settings); the library, progress and
/// settings sections stream instead.
final class BackupSectionExport {
  const BackupSectionExport(this.json, {this.attachments = const {}});

  /// The section's document: `null`, `bool`, `num`, `String`, `List` or
  /// `Map<String, Object?>` (nested). Written with sorted keys.
  final Object? json;

  /// Extra files by name, stored as `sections/<id>/<name>` in the archive.
  /// Names are relative paths (no `..`, never absolute).
  final Map<String, Uint8List> attachments;
}

/// A part of a backup that a feature owns.
///
/// File references inside [BackupSectionExport.json] must be relative paths
/// (never an absolute path or the storage root): the backup is restored on
/// another device or after the app container moved.
abstract interface class BackupSection {
  /// Stable id: letters, digits, `_` and `-`, starting with a lower-case
  /// letter (camelCase such as `companionTexts` is fine), at most 64
  /// characters. Not one of [reservedBackupSectionIds].
  String get id;

  /// The version of this section's document format, 1 or more. Bump it when
  /// the document changes shape; restore uses it to read old backups.
  int get version;

  /// Produces the section. A thrown error skips this section (it is listed in
  /// the result) and never stops the rest of the export.
  Future<BackupSectionExport> export(BackupExportContext context);

  /// Restores the section from a backup (task 1.12). Called only when
  /// [BackupSectionImport.version] is at most [version]; writes go through
  /// [BackupRestoreContext.database] and run in their own savepoint inside
  /// the import transaction, so a throw undoes this section's writes only:
  /// the core library data is still restored and the section is reported as
  /// skipped. Throw [BackupSectionRestoreUnsupported] when the section cannot
  /// be restored at all.
  Future<void> restore(BackupSectionImport data, BackupRestoreContext context);
}

/// How a backup is combined with the library (task 1.12).
enum BackupImportMode {
  /// The backup's books, folders, progress and settings are added; what the
  /// library already holds wins on every conflict.
  merge,

  /// The library's books, folders and their progress are replaced by the
  /// backup's; settings the backup does not hold are kept.
  replace,
}

/// One optional section as read from a backup.
final class BackupSectionImport {
  const BackupSectionImport({
    required this.id,
    required this.version,
    required this.json,
    this.attachments = const {},
  });

  /// The section id.
  final String id;

  /// The section version the backup was written with.
  final int version;

  /// The decoded document.
  final Object? json;

  /// The section's attachments by name.
  final Map<String, Uint8List> attachments;
}

/// Facts a section may use while restoring.
final class BackupRestoreContext {
  const BackupRestoreContext({
    required this.mode,
    required this.formatVersion,
    required this.restoredBookIds,
    required this.database,
    this.notes,
  });

  /// Where [note] collects messages; null when nobody listens.
  final List<String>? notes;

  /// Tells the user something about this section's restore (for example how
  /// many rows were left out). The import reports it as a notice.
  void note(String message) => notes?.add(message);

  /// Merge or replace.
  final BackupImportMode mode;

  /// The backup's format version.
  final int formatVersion;

  /// Ids of the books this import wrote. A section restores rows of these
  /// books only: in merge mode a book the library already held is kept as it
  /// is, with its own feature data.
  final Set<String> restoredBookIds;

  /// The library database; queries join the import transaction.
  final LibraryDatabase database;
}

/// Thrown by [BackupSection.restore] when the section cannot be restored.
final class BackupSectionRestoreUnsupported implements Exception {
  const BackupSectionRestoreUnsupported(this.sectionId);

  /// The section.
  final String sectionId;

  @override
  String toString() =>
      'BackupSectionRestoreUnsupported($sectionId): this section cannot be '
      'restored by this version';
}

/// A [BackupSection] made from a function.
final class FunctionBackupSection implements BackupSection {
  const FunctionBackupSection({
    required this.id,
    required this.version,
    required this._export,
    this._restore,
  });

  @override
  final String id;

  @override
  final int version;

  final Future<BackupSectionExport> Function(BackupExportContext) _export;

  final Future<void> Function(BackupSectionImport, BackupRestoreContext)?
  _restore;

  @override
  Future<BackupSectionExport> export(BackupExportContext context) =>
      _export(context);

  /// Runs the restore function, or throws [BackupSectionRestoreUnsupported]
  /// when none was given.
  @override
  Future<void> restore(
    BackupSectionImport data,
    BackupRestoreContext context,
  ) async {
    final restore = _restore;
    if (restore == null) throw BackupSectionRestoreUnsupported(id);
    await restore(data, context);
  }
}

/// The optional sections registered for backup, by id.
final class BackupSectionRegistry {
  final Map<String, BackupSection> _sections = {};

  /// Registers [section]. Throws [ArgumentError] for an invalid or reserved
  /// id, a version below 1, or an id that is already registered.
  void register(BackupSection section) {
    final id = section.id;
    if (!_sectionId.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Not a valid backup section id');
    }
    if (reservedBackupSectionIds.contains(id)) {
      throw ArgumentError.value(id, 'id', 'Reserved backup section id');
    }
    if (section.version < 1) {
      throw ArgumentError.value(section.version, 'version', 'Must be >= 1');
    }
    if (_sections.containsKey(id)) {
      throw ArgumentError.value(id, 'id', 'Backup section already registered');
    }
    _sections[id] = section;
  }

  /// The registered sections, sorted by id.
  List<BackupSection> get sections => [
    for (final id in _sections.keys.toList()..sort()) _sections[id]!,
  ];

  /// The section registered under [id], or null.
  BackupSection? operator [](String id) => _sections[id];
}

/// An optional section after it was exported and checked, ready to write.
final class PreparedBackupSection {
  PreparedBackupSection._(
    this.id,
    this.version,
    this.document,
    this.attachments,
  );

  /// The section id.
  final String id;

  /// The section version.
  final int version;

  /// The canonical JSON bytes of the document.
  final List<int> document;

  /// Attachments in name order.
  final List<MapEntry<String, Uint8List>> attachments;

  /// Runs [section] and validates the result. Throws on any problem.
  static Future<PreparedBackupSection> prepare(
    BackupSection section,
    BackupExportContext context,
  ) async {
    final out = await section.export(context);
    final document = canonicalJson(out.json);
    final names = out.attachments.keys.toList()..sort();
    for (final name in names) {
      RelativePath.parse(name);
    }
    return PreparedBackupSection._(section.id, section.version, document, [
      for (final n in names) MapEntry(n, out.attachments[n]!),
    ]);
  }
}
