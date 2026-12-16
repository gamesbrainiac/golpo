/// The production [LinkedDocumentReader]: `pread` on the descriptor that
/// `DocumentAccess.open` returned (add-library design L3).
library;

import 'dart:isolate';
import 'dart:typed_data';

import '../../import/import_file_system.dart';
import '../../metadata_reader.dart';
import '../document_access.dart';
import '../linked_document_reader.dart';
import 'descriptor_file.dart';
import 'fd_reader.dart';

/// Reads linked documents through [FdReader]s that do not own the
/// descriptor (the platform's handle table does; the pipeline gives it back
/// with `DocumentAccess.close`).
///
/// With [metadataInIsolate] the tag, chapter and duration readers run in a
/// short-lived isolate, like `IsolateMetadataReader` does for copied files;
/// a descriptor is valid in every isolate of the process, so only the
/// number crosses.
final class FdLinkedDocumentReader implements LinkedDocumentReader {
  const FdLinkedDocumentReader({this.metadataInIsolate = true, this.syscalls});

  /// The system calls the readers make; null is libc. Tests pass a counting
  /// wrapper (with [metadataInIsolate] false, so the count is in-process).
  final FdSyscalls? syscalls;

  /// Whether [readMetadata] runs in its own isolate.
  final bool metadataInIsolate;

  @override
  ChunkReader chunks(String uri, OpenedDocument document) => _OwningChunkReader(
    FdReader(
      document.fd,
      length: document.sizeBytes,
      label: uri,
      syscalls: syscalls,
    ),
  );

  @override
  Future<AudioMetadata> readMetadata(
    String uri,
    OpenedDocument document,
    AudioFormat format,
  ) async {
    final fd = document.fd;
    final length = document.sizeBytes;
    final sys = syscalls;
    AudioMetadata read() {
      final FdReader reader;
      try {
        reader = FdReader(fd, length: length, label: uri, syscalls: sys);
      } on FdReadException catch (e) {
        throw MetadataReadException(MetadataReadErrorKind.corruptFile, '$e');
      }
      try {
        return readDescriptorMetadata(reader, format);
      } finally {
        reader.close();
      }
    }

    return metadataInIsolate ? Isolate.run(read) : read();
  }
}

/// An [FdChunkReader] that also frees its [FdReader]'s buffer on [close]
/// (the descriptor stays open: the reader does not own it).
final class _OwningChunkReader implements ChunkReader {
  _OwningChunkReader(this._reader) : _chunks = FdChunkReader(_reader);

  final FdReader _reader;
  final FdChunkReader _chunks;

  @override
  Future<int> readInto(Uint8List buffer, int length) =>
      _chunks.readInto(buffer, length);

  @override
  Future<void> setPosition(int position) => _chunks.setPosition(position);

  @override
  Future<void> close() async {
    await _chunks.close();
    _reader.close();
  }
}
