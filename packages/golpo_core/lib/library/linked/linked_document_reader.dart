import '../import/import_file_system.dart';
import '../metadata_reader.dart';
import 'document_access.dart';

/// Reads documents opened with [DocumentAccess.open] (add-library design
/// L3). The import pipeline opens and closes the documents; a reader only
/// reads the descriptor it is handed and never closes it.
///
/// The app uses `FdLinkedDocumentReader` (`pread` on the descriptor, from
/// `package:golpo_core/library_import_io.dart`); host tests use the fake in
/// `package:golpo_core/library/testing.dart`, which serves bytes by URI.
abstract interface class LinkedDocumentReader {
  /// A sequential reader over [document] (the open descriptor of [uri]), for
  /// the content hashes. Closing it releases the reader's own resources,
  /// never the descriptor.
  ChunkReader chunks(String uri, OpenedDocument document);

  /// Tags, chapters, cover and duration of [document] (the open descriptor
  /// of [uri]) read as [format], which comes from the display name because
  /// a descriptor has no extension. Throws [MetadataReadException].
  Future<AudioMetadata> readMetadata(
    String uri,
    OpenedDocument document,
    AudioFormat format,
  );
}
