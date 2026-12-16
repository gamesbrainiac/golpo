import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';

/// The system picker used to link files in place instead of copying them
/// (add-library design L1, L7): every document or tree it returns already
/// has a persisted read grant. A separate seam from `FilePickerGateway`, which
/// copies; the linking import (LIB-222) can fold both into one gateway.
abstract interface class LinkedFilePicker {
  /// Opens the picker for one or more audio files and returns their document
  /// URIs, each with a persisted grant taken. Null when the user cancelled.
  /// Throws when the picker could not be opened.
  Future<List<String>?> pickDocuments();

  /// Opens the folder picker and returns the tree URI with a persisted grant
  /// taken. Null when the user cancelled. Throws when it could not be opened.
  Future<String?> pickTree();
}

/// The linking picker on the app's file picker gateway: the same system
/// picker "Add books" uses, so every document or tree it returns already
/// holds a persisted grant (an Android pick is linked, never copied).
final class GatewayLinkedFilePicker implements LinkedFilePicker {
  const GatewayLinkedFilePicker(this._gateway);

  final FilePickerGateway _gateway;

  @override
  Future<List<String>?> pickDocuments() async {
    final picked = await _gateway.pickFiles();
    if (picked == null) return null;
    try {
      if (picked.linked.isEmpty) {
        // Nothing was linked: the grant was lost, or this platform copies.
        if (picked.lostAccess.isEmpty && picked.paths.isEmpty) return null;
        throw StateError('The picked files could not be linked.');
      }
      return [for (final s in picked.linked) s.documentUri];
    } finally {
      await picked.release();
    }
  }

  @override
  Future<String?> pickTree() => _gateway.pickFolder();
}

/// The linking picker the app uses. Overridden in tests with a fake.
final linkedFilePickerProvider = Provider<LinkedFilePicker>(
  (ref) => GatewayLinkedFilePicker(ref.watch(filePickerGatewayProvider)),
);
