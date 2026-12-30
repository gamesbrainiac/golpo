import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The one editor of a book's title, author and cover: the edit screen and the
/// plugin candidate sheet (PLG-810) both call `BookEditor.edit` on it. The
/// image is re-encoded on a short-lived isolate so a large cover never stalls
/// the UI.
final bookEditorProvider = FutureProvider<BookEditor>((ref) async {
  return BookEditor(
    repository: await ref.watch(libraryRepositoryProvider.future),
    resolver: await ref.watch(storageResolverProvider.future),
    fileSystem: ref.watch(libraryFileSystemProvider),
    encodeCover: ref.watch(coverEncoderProvider),
  );
});

/// Removes the details a removed plugin added, with their unused cover files.
final pluginDetailsCleanupProvider = FutureProvider<PluginDetailsCleanup>((
  ref,
) async {
  return PluginDetailsCleanup(
    repository: await ref.watch(libraryRepositoryProvider.future),
    resolver: await ref.watch(storageResolverProvider.future),
    fileSystem: ref.watch(libraryFileSystemProvider),
  );
});

/// Re-encodes a picked cover image; an isolate in the app, replaced in tests.
final coverEncoderProvider =
    Provider<Future<CoverImage?> Function(Uint8List bytes)>(
      (ref) =>
          (bytes) => Isolate.run(() => reencodeCover(bytes)),
    );

/// Lets the user pick an image file for a cover.
abstract interface class CoverImagePicker {
  /// The bytes of the chosen image, or null when the user cancelled. A file
  /// larger than [CoverLimits.maxInputBytes] comes back empty, which the
  /// editor refuses as unreadable. Throws when the picker cannot open.
  Future<Uint8List?> pickImage();
}

/// The system picker on the `file_picker` plugin.
final class PluginCoverImagePicker implements CoverImagePicker {
  const PluginCoverImagePicker();

  @override
  Future<Uint8List?> pickImage() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose a cover image',
      type: FileType.image,
    );
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null) return null;
    final file = File(path);
    try {
      if (await file.length() > CoverLimits.maxInputBytes) return Uint8List(0);
      return await file.readAsBytes();
    } finally {
      // Android stages the picked file in the app's cache.
      try {
        await FilePicker.clearTemporaryFiles();
      } on Object {
        // Not supported on every platform.
      }
    }
  }
}

/// The cover picker the app uses. Overridden in tests with a fake.
final coverImagePickerProvider = Provider<CoverImagePicker>(
  (ref) => const PluginCoverImagePicker(),
);
