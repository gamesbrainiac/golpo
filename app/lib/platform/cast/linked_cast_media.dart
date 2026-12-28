import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

/// The media the Cast file server hands out for a file of a **linked** book
/// (a `content:` address): the document is opened by the platform and read in
/// place through its descriptor, which is given back when the server session
/// ends. Files with any other address are served from their path.
///
/// Throws a [DocumentException] when the document cannot be opened.
Future<CastMedia> castMediaOf(
  BackendSource source,
  DocumentAccess documents,
) async {
  final uri = Uri.tryParse(source.location);
  if (uri == null || uri.scheme != 'content') {
    return CastFileMedia(
      uri != null && uri.scheme == 'file' ? uri.toFilePath() : source.location,
    );
  }
  final opened = await documents.open(source.location);
  return CastDecryptedMedia(
    source: _LinkedSource(
      documents,
      opened,
      FdReader(opened.fd, length: opened.sizeBytes),
    ),
    fileName: source.location,
  );
}

/// The bytes of an open document. The platform owns the descriptor.
final class _LinkedSource implements DecryptingSource {
  _LinkedSource(this._documents, this._opened, this._reader);

  final DocumentAccess _documents;
  final OpenedDocument _opened;
  final FdReader _reader;

  @override
  int get length => _reader.length;

  @override
  Stream<List<int>> read(int start, int end) async* {
    var at = start;
    while (at < end) {
      final bytes = Uint8List(min(FdReader.chunkSize, end - at));
      final got = _reader.readInto(at, bytes);
      if (got == 0) return;
      yield got == bytes.length ? bytes : Uint8List.sublistView(bytes, 0, got);
      at += got;
    }
  }

  @override
  Future<void> close() async {
    _reader.close();
    await _documents.close(_opened.handle);
  }
}
