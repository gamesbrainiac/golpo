import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

/// The format of each of [sources]: a lower-case extension, or an empty string
/// when it is not known, and then the book is not cast (add-playback task 7.26).
///
/// It is the extension the address ends in. A **linked** book has a `content:`
/// address, which often ends in no extension: then it is what the document's
/// display name and MIME type say ([DocumentFormat]). A document that cannot
/// be looked up has no known format. Neither the name nor the address leaves
/// this function.
Future<List<String>> castFormatsOf(
  List<BackendSource> sources,
  DocumentAccess documents,
) async {
  final formats = <String>[];
  final asked = <int>[];
  for (final (i, source) in sources.indexed) {
    final linked = _isLinked(source);
    final format = linked
        ? DocumentFormat.extensionIn(source.location)
        : CastReceiverFormats.extensionOf(source.location).toLowerCase();
    formats.add(format);
    if (linked && format.isEmpty) asked.add(i);
  }
  if (asked.isEmpty) return formats;
  try {
    final stats = await documents.stat([
      for (final i in asked) sources[i].location,
    ]);
    if (stats.length != asked.length) return formats;
    for (final (at, stat) in stats.indexed) {
      if (!stat.isOk) continue;
      formats[asked[at]] = DocumentFormat.of(
        displayName: stat.displayName,
        mimeType: stat.mimeType,
      );
    }
  } on Object {
    // The provider gave no answer: the formats stay unknown.
  }
  return formats;
}

bool _isLinked(BackendSource source) =>
    Uri.tryParse(source.location)?.scheme == 'content';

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
  if (!_isLinked(source)) {
    final uri = Uri.tryParse(source.location);
    return CastFileMedia(
      uri != null && uri.scheme == 'file' ? uri.toFilePath() : source.location,
    );
  }
  final format = (await castFormatsOf([source], documents)).single;
  final opened = await documents.open(source.location);
  return CastDecryptedMedia(
    source: _LinkedSource(
      documents,
      opened,
      FdReader(opened.fd, length: opened.sizeBytes),
    ),
    // Only the format is read from it.
    fileName: 'document.$format',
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
