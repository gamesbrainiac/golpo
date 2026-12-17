import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Saves an exported log through the platform's save dialog (the same
/// `file_picker` package the app already uses for importing). A seam so
/// tests do not open a native dialog.
abstract interface class LogExporter {
  /// Offers [bytes] as [fileName]; true when saved, false when the user
  /// closed the dialog. Throws when saving fails.
  Future<bool> save({required String fileName, required Uint8List bytes});
}

final class FilePickerLogExporter implements LogExporter {
  const FilePickerLogExporter();

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'text/plain',
    );
    return saved != null;
  }
}

final pluginLogExporterProvider = Provider<LogExporter>(
  (ref) => const FilePickerLogExporter(),
);
