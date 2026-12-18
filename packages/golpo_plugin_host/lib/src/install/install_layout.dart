/// On-disk layout of installed plugins (task 5.4 of add-plugin-runtime;
/// design D6: "Bundles are stored under the app-support directory
/// `plugins/<id>/<version>/`").
///
/// ```text
/// <root>/                      injected (app support directory in the app)
///   staging/                   one directory per install in progress
///     install-<random>/        owned by one install, removed on every exit
///       golpo-staging-<random>/  the archive reader's files; renamed into
///                                place on commit
///   plugins/
///     <id>/                    only for ids with a `plugin_installs` row
///       <version>/             manifest.json, the bundle, icon, signature
/// ```
///
/// **One volume.** Commit renames the staged directory to
/// `plugins/<id>/<version>`; a rename is atomic only within one file system,
/// so `staging/` and `plugins/` are siblings under one root, created by the
/// installer itself. If they ever end up on different volumes the rename
/// fails (`EXDEV`) and the install fails cleanly; there is deliberately no
/// copy fallback, which would not be atomic.
///
/// **Permissions.** Every directory the installer creates is made with
/// `Directory.createTemp` (mkdtemp, mode 0700) and, where it needs a fixed
/// name, renamed into place, because `dart:io` has no chmod. Staged files
/// are created by the archive reader with the process umask; they are never
/// executable (the reader creates them with default file permissions) and
/// sit inside 0700 directories.
///
/// **Names.** Directory names come from the verified manifest only, and are
/// checked again here by [installPathSegmentProblem] at the point of use.
library;

import 'dart:io';

import '../policy.dart';

/// Name of the staging directory under the root.
const String stagingDirectoryName = 'staging';

/// Name of the installed-plugins directory under the root.
const String pluginsDirectoryName = 'plugins';

/// Directory (under the install root) of pending-removal tombstones.
const String removalsDirectoryName = 'removals';

final _segment = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]*$');

/// Why [segment] cannot be one directory name under `plugins/`, or null when
/// it can: it must be 1 to [maxInstallPathSegmentChars] ASCII letters,
/// digits, `.`, `_`, `+` or `-`, start with a letter or digit (so no `.`,
/// `..`, dots-only or hidden names, which the installer reserves for its
/// own temporary entries) and contain no `..`.
String? installPathSegmentProblem(String segment) {
  if (segment.isEmpty) return 'empty';
  if (segment.length > maxInstallPathSegmentChars) return 'too long';
  if (!_segment.hasMatch(segment)) return 'characters not allowed';
  if (segment.contains('..')) return 'contains ..';
  return null;
}

/// The directories of one installer root.
final class InstallLayout {
  /// [root] must exist; its real path (symbolic links resolved) is used.
  InstallLayout(Directory root)
    : root = Directory(root.resolveSymbolicLinksSync());

  /// The resolved root.
  final Directory root;

  String get _sep => Platform.pathSeparator;

  /// `<root>/staging`.
  Directory get stagingDir =>
      Directory('${root.path}$_sep$stagingDirectoryName');

  /// `<root>/plugins`.
  Directory get pluginsDir =>
      Directory('${root.path}$_sep$pluginsDirectoryName');

  /// `<root>/plugins/<id>`. Throws [ArgumentError] for an unsafe [pluginId].
  Directory pluginDir(String pluginId) {
    _check('pluginId', pluginId);
    return Directory('${pluginsDir.path}$_sep$pluginId');
  }

  /// `<root>/plugins/<id>/<version>`. Throws [ArgumentError] for an unsafe
  /// [pluginId] or [version].
  Directory versionDir(String pluginId, String version) {
    _check('version', version);
    return Directory('${pluginDir(pluginId).path}$_sep$version');
  }

  /// The path of `<root>/plugins/<id>/<version>` relative to the root, with
  /// `/` separators (for reports).
  static String relativeVersionPath(String pluginId, String version) =>
      '$pluginsDirectoryName/$pluginId/$version';

  /// `<root>/removals`: pending-removal tombstones (task 5.9).
  Directory get removalsDir =>
      Directory('${root.path}$_sep$removalsDirectoryName');

  /// `<root>/removals/<id>`, the tombstone of a removal of [pluginId] that
  /// began and did not finish. Throws [ArgumentError] for an unsafe id.
  File removalTombstone(String pluginId) {
    _check('pluginId', pluginId);
    return File('${removalsDir.path}$_sep$pluginId');
  }

  /// Whether a removal of [pluginId] is pending: any entry (a link
  /// included, never followed) at its tombstone path. While it is, the id
  /// must not be installed or updated (design D9: data is never inherited
  /// by a fresh install; the removal's leftovers are still to be wiped).
  Future<bool> isRemovalPending(String pluginId) async =>
      installPathSegmentProblem(pluginId) == null &&
      await FileSystemEntity.type(
            removalTombstone(pluginId).path,
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound;

  /// Creates `staging/` and `plugins/` (mode 0700) when absent, and checks
  /// that both are real directories, not links. Throws
  /// [FileSystemException] otherwise.
  Future<void> ensure() async {
    await ensurePrivateDirectory(stagingDir);
    await ensurePrivateDirectory(pluginsDir);
  }

  static void _check(String name, String value) {
    final problem = installPathSegmentProblem(value);
    if (problem != null) {
      throw ArgumentError.value(
        value,
        name,
        'not a safe directory name: $problem',
      );
    }
  }
}

/// Creates [dir] with mode 0700 (via a temporary directory in its parent,
/// renamed into place) unless it exists. An existing entry that is not a
/// directory, or is a link, is an error: the installer never follows links
/// it did not make.
Future<void> ensurePrivateDirectory(Directory dir) async {
  final type = await FileSystemEntity.type(dir.path, followLinks: false);
  if (type == FileSystemEntityType.directory) return;
  if (type != FileSystemEntityType.notFound) {
    throw FileSystemException('not a directory', dir.path);
  }
  final temp = await dir.parent.createTemp('.tmp-');
  try {
    await temp.rename(dir.path);
  } on FileSystemException {
    await _deleteQuietly(temp);
    // Lost a race with another creator: fine if a directory is there now.
    final now = await FileSystemEntity.type(dir.path, followLinks: false);
    if (now != FileSystemEntityType.directory) rethrow;
  }
}

/// Deletes [entity] without following links: a link is removed, never its
/// target. Missing entries are ignored. Errors propagate.
Future<void> deleteEntry(String path) async {
  final type = await FileSystemEntity.type(path, followLinks: false);
  switch (type) {
    case FileSystemEntityType.notFound:
      return;
    case FileSystemEntityType.link:
      await Link(path).delete();
    case FileSystemEntityType.directory:
      // Recursive delete removes links found inside without following them.
      await Directory(path).delete(recursive: true);
    default:
      await File(path).delete();
  }
}

Future<void> _deleteQuietly(Directory dir) async {
  try {
    await deleteEntry(dir.path);
  } on FileSystemException {
    // Best effort; recovery removes leftovers.
  }
}

/// The last path segment of [path].
String baseNameOf(String path) {
  final parts = path.split(Platform.pathSeparator);
  return parts.isEmpty ? path : parts.last;
}
