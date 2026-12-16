import 'dart:math';
import 'dart:typed_data';

import '../import/import_file_system.dart';
import '../linked/document_access.dart';
import '../linked/fake_document_access.dart';
import '../linked/linked_document_reader.dart';
import '../metadata_reader.dart';

/// A [LinkedDocumentReader] for host tests: serves each document's bytes
/// and metadata by URI (a [FakeDocumentAccess] descriptor is not a real
/// one). With [access] every read checks that the handle it was given is
/// still open there, so a read after `close` fails the test.
final class FakeLinkedDocumentReader implements LinkedDocumentReader {
  FakeLinkedDocumentReader({this.access});

  /// The access whose handles must be open during reads, if any.
  final FakeDocumentAccess? access;

  /// Bytes of each document; a document without an entry reads as zeros of
  /// its opened size.
  final Map<String, Uint8List> bytes = {};

  /// What [readMetadata] answers per document: an [AudioMetadata] or a
  /// [MetadataReadException] to throw. Without an entry the read fails as
  /// `corruptFile`.
  final Map<String, Object> metadata = {};

  /// Bytes read per document, hashes and metadata reads together.
  final Map<String, int> bytesRead = {};

  /// Documents whose metadata was read, in call order.
  final List<String> metadataReads = [];

  void _checkOpen(OpenedDocument document) {
    final a = access;
    if (a != null && !a.openHandles.contains(document.handle)) {
      throw StateError('read of closed handle ${document.handle}');
    }
  }

  @override
  ChunkReader chunks(String uri, OpenedDocument document) {
    _checkOpen(document);
    return _BytesChunkReader(this, uri, document);
  }

  @override
  Future<AudioMetadata> readMetadata(
    String uri,
    OpenedDocument document,
    AudioFormat format,
  ) async {
    _checkOpen(document);
    metadataReads.add(uri);
    final result = metadata[uri];
    if (result is MetadataReadException) throw result;
    if (result is! AudioMetadata) {
      throw MetadataReadException(
        MetadataReadErrorKind.corruptFile,
        'no fake metadata for $uri',
      );
    }
    return result;
  }
}

final class _BytesChunkReader implements ChunkReader {
  _BytesChunkReader(this._owner, this._uri, this._document);

  final FakeLinkedDocumentReader _owner;
  final String _uri;
  final OpenedDocument _document;
  int _position = 0;
  bool _closed = false;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    if (_closed) throw StateError('read after close');
    _owner._checkOpen(_document);
    final data = _owner.bytes[_uri];
    final size = data?.length ?? _document.sizeBytes;
    final n = max(0, min(min(length, buffer.length), size - _position));
    if (data != null) {
      buffer.setRange(0, n, data, _position);
    } else {
      buffer.fillRange(0, n, 0);
    }
    _position += n;
    _owner.bytesRead[_uri] = (_owner.bytesRead[_uri] ?? 0) + n;
    return n;
  }

  @override
  Future<void> setPosition(int position) async => _position = position;

  @override
  Future<void> close() async => _closed = true;
}
