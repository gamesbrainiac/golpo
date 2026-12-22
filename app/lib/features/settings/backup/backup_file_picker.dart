import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A backup file the user chose, readable as a path.
final class PickedBackup {
  const PickedBackup(this.path, {this.onRelease});

  final String path;
  final Future<void> Function()? onRelease;

  /// Removes the staged copy the picker made, if any.
  Future<void> release() async => onRelease?.call();
}

/// The system picker for one backup file, behind an interface for tests.
abstract interface class BackupFilePicker {
  /// Opens the picker; null when the user cancelled. Throws when it could
  /// not be opened.
  Future<PickedBackup?> pick();
}

/// The picker on `file_picker`: the plugin copies the document into the
/// app's cache, and [PickedBackup.release] deletes that copy.
final class PluginBackupFilePicker implements BackupFilePicker {
  const PluginBackupFilePicker();

  @override
  Future<PickedBackup?> pick() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose a Golpo backup',
      type: FileType.any,
    );
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null) return null;
    return PickedBackup(
      path,
      onRelease: () async {
        try {
          await File(path).delete();
        } on FileSystemException {
          // The system clears the cache folder anyway.
        }
      },
    );
  }
}

/// The picker of the running app. Overridden in tests.
final backupFilePickerProvider = Provider<BackupFilePicker>(
  (ref) => const PluginBackupFilePicker(),
);
