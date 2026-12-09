/// The registry through which features add optional sections to a backup.
library;

import 'dart:typed_data';

import '../../src/plugins/canonical_json.dart';
import '../relative_path.dart';

/// Ids of the sections the library itself writes. Optional sections cannot
/// use them (nor `manifest`).
const Set<String> reservedBackupSectionIds = {
  'library',
  'manifest',
  'progress',
  'settings',
};

final _sectionId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');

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
  /// Stable id: lower-case letters, digits, `_` and `-`, starting with a
  /// letter, at most 64 characters. Not one of [reservedBackupSectionIds].
  String get id;

  /// The version of this section's document format, 1 or more. Bump it when
  /// the document changes shape; restore uses it to read old backups.
  int get version;

  /// Produces the section. A thrown error skips this section (it is listed in
  /// the result) and never stops the rest of the export.
  Future<BackupSectionExport> export(BackupExportContext context);
}

/// A [BackupSection] made from a function.
final class FunctionBackupSection implements BackupSection {
  const FunctionBackupSection({
    required this.id,
    required this.version,
    required this._export,
  });

  @override
  final String id;

  @override
  final int version;

  final Future<BackupSectionExport> Function(BackupExportContext) _export;

  @override
  Future<BackupSectionExport> export(BackupExportContext context) =>
      _export(context);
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
