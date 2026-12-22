/// The system file picker for companion texts (task TXT-115 of
/// add-companion-texts; design "Add a file").
///
/// The picker hands back a readable file with its name and size; the copy
/// into the app's staging folder, the sniffing by content and every refusal
/// belong to the core ingest pipeline. The original the user chose is only
/// read, never modified or moved.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A file the user chose, readable by [path].
///
/// On Android and iOS the picker plugin itself resolves the content URI or
/// the security-scoped URL into a readable path in the app's cache (the same
/// seam the plugin package picker uses), so [path] is a cache copy that the
/// caller discards with [TextFilePicker.discard] once the text is linked or
/// the attempt ended.
final class PickedTextFile {
  /// A picked file.
  const PickedTextFile({
    required this.name,
    required this.sizeBytes,
    required this.path,
  });

  /// The name the user knows the file by (`Dracula.epub`); a hint only: the
  /// format is decided by content.
  final String name;

  /// Length in bytes.
  final int sizeBytes;

  /// Where the bytes can be read.
  final String path;

  @override
  String toString() => 'PickedTextFile($name, $sizeBytes bytes)';
}

/// Picks one text file.
abstract interface class TextFilePicker {
  /// Opens the system picker; null when the user dismissed it.
  Future<PickedTextFile?> pick();

  /// Removes the picker's own temporary copy of [file] (best effort). Never
  /// the user's original.
  Future<void> discard(PickedTextFile file);
}

/// The production picker over `file_picker`.
///
/// It is NOT filtered by type: Android's type table does not know every
/// e-book extension (a `.mobi` filter can hide MOBI files) and the ingest
/// decides by content anyway, so a file of another kind is refused there
/// with "Golpo can link EPUB, MOBI and TXT files". Only a device can show
/// which files the system picker lists and that a content URI or a
/// security-scoped URL resolves to a readable path.
final class SystemTextFilePicker implements TextFilePicker {
  /// The system picker.
  const SystemTextFilePicker();

  @override
  Future<PickedTextFile?> pick() async {
    final picked = await FilePicker.pickFiles(dialogTitle: 'Choose a text');
    for (final file in picked) {
      final path = file.path;
      if (path == null) continue;
      final size = await File(path).length();
      return PickedTextFile(name: file.name, sizeBytes: size, path: path);
    }
    return null;
  }

  @override
  Future<void> discard(PickedTextFile file) async {
    // On a phone the path is the plugin's cache copy. Elsewhere it can be the
    // user's own file, which is never deleted.
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final f = File(file.path);
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // Best effort: the picker's cache is swept by the system.
    }
  }
}

/// The picker; overridden in tests.
final textFilePickerProvider = Provider<TextFilePicker>(
  (ref) => const SystemTextFilePicker(),
);
