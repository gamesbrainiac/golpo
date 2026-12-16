import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// The picker before the linking picker exists in the app (LIB-222 supplies
/// the real one): opening it fails, so "Find the file" for a linked book says
/// the picker could not be opened and changes nothing.
final class UnavailableLinkedFilePicker implements LinkedFilePicker {
  const UnavailableLinkedFilePicker();

  @override
  Future<List<String>?> pickDocuments() =>
      Future.error(StateError('The linking picker is not available yet.'));

  @override
  Future<String?> pickTree() =>
      Future.error(StateError('The linking picker is not available yet.'));
}

/// The linking picker the app uses. Overridden in tests with a fake.
final linkedFilePickerProvider = Provider<LinkedFilePicker>(
  (ref) => const UnavailableLinkedFilePicker(),
);
