import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Files chosen in the system picker, readable as plain file paths.
///
/// On Android and iOS the picker plugin copies each chosen document into the
/// app's cache first, so [paths] are cache copies. Whoever imported them MUST
/// call [release] afterwards (also when the import failed or was cancelled),
/// which deletes the copies.
class PickedFiles {
  PickedFiles(List<String> paths, {this._onRelease})
    : paths = List.unmodifiable(paths);

  /// Absolute paths of the chosen files, in the order they were chosen.
  final List<String> paths;

  final Future<void> Function()? _onRelease;
  bool _released = false;

  /// Deletes the staged copies. Safe to call more than once.
  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _onRelease?.call();
  }
}

/// The system file picker, behind an interface so tests use a fake.
abstract interface class FilePickerGateway {
  /// Whether [pickFolder] gives a directory the app can traverse as a path.
  ///
  /// False on Android, where the system folder picker returns a
  /// `content://` tree URI, not a directory the import code can list.
  bool get canPickFolder;

  /// Opens the picker for one or more audio files. Null when the user
  /// cancelled. Throws when the picker could not be opened.
  Future<PickedFiles?> pickFiles();

  /// Opens the folder picker. Null when the user cancelled.
  Future<String?> pickFolder();
}

/// The [FilePickerGateway] on the `file_picker` plugin (MIT).
///
/// Android uses the Storage Access Framework (no storage permission is
/// requested) and iOS the document picker. Files are listed with the
/// "any file" filter and checked by the import preflight: a filter by
/// extension would hide `.m4b` and `.opus` files on devices whose MIME tables
/// do not know them.
class PluginFilePickerGateway implements FilePickerGateway {
  const PluginFilePickerGateway();

  /// Folder import needs a real directory path: only desktop platforms give
  /// one. Android returns a `content://` tree URI, and iOS hands out a
  /// security-scoped URL the plugin does not open for reading, so the option
  /// is held back on both until it is verified on a device.
  @override
  bool get canPickFolder =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  @override
  Future<PickedFiles?> pickFiles() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose audio files',
    );
    final paths = <String>[
      for (final file in picked)
        if (file.path != null) file.path!,
    ];
    if (paths.isEmpty) return null;
    return PickedFiles(paths, onRelease: () => _deleteStaged(paths));
  }

  @override
  Future<String?> pickFolder() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Choose a folder of audio files',
    );
    if (uri == null || uri.scheme != 'file') return null;
    return uri.toFilePath();
  }

  Future<void> _deleteStaged(List<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
        // Android stages each file in `cache/file_picker/<uuid>/`.
        final dir = file.parent;
        if (p.basename(dir.parent.path) == 'file_picker' &&
            await dir.exists()) {
          await dir.delete();
        }
      } on FileSystemException {
        // Best effort; the plugin's own cache sweep below catches the rest.
      }
    }
    try {
      await FilePicker.clearTemporaryFiles();
    } on Object {
      // Not supported on every platform; nothing else to do.
    }
  }
}

/// The picker the app uses. Overridden in tests with a fake.
final filePickerGatewayProvider = Provider<FilePickerGateway>(
  (ref) => const PluginFilePickerGateway(),
);
