/// The file extension of a staged download file (task SRD-340).
///
/// Staged files are named `staged/<ordinal>.<extension>`. The library's
/// import pipeline knows an audio file's format by its extension, so the
/// extension is derived once, here, from the descriptor's MIME type, and
/// every place that names a staged path (the finisher, the decryptor, the
/// reconciler, the book source and the hand-off request) goes through
/// [DownloadPaths.stagedFileOf].
///
/// Unknown MIME types:
/// * audiobook: null. The importer only checks a file's header against the
///   format its extension names (`headerMatchesFormat`); it cannot tell
///   which format a header belongs to (an ID3 tag fits MP3, AAC and FLAC; an
///   MPEG sync fits MP3 and AAC), so a guess would fail later at hand-off.
///   The finisher fails the file with [unsupportedFormatCode] instead.
/// * text: [textFallbackExtension]. Text ingest decides the format from the
///   staged bytes, never from the name, so any file stays importable.
library;

import '../../library/db/tables.dart' show DownloadKind;

/// `error_code` of a file whose MIME type names no format the library can
/// import (an audiobook file of an unknown type).
const unsupportedFormatCode = 'unsupported-format';

/// Extension of a text file whose MIME type is not recognised; ingest sniffs
/// the content.
const textFallbackExtension = 'bin';

/// The extension for [mimeType] of a file of [kind], or null when the file
/// cannot be imported (see the library comment). Parameters (`; charset=`)
/// and case are ignored.
String? stagedExtensionForMime(DownloadKind kind, String mimeType) {
  final type = mimeType.split(';').first.trim().toLowerCase();
  switch (kind) {
    case DownloadKind.audiobook:
      return _audio[type];
    case DownloadKind.text:
      return _text[type] ?? textFallbackExtension;
  }
}

const _audio = <String, String>{
  'audio/mpeg': 'mp3',
  'audio/mp3': 'mp3',
  'audio/mpeg3': 'mp3',
  'audio/mp4': 'm4a',
  'audio/m4a': 'm4a',
  'audio/x-m4a': 'm4a',
  'audio/x-m4b': 'm4b',
  'audio/m4b': 'm4b',
  'audio/aac': 'aac',
  'audio/aacp': 'aac',
  'audio/flac': 'flac',
  'audio/x-flac': 'flac',
  'audio/ogg': 'opus',
  'audio/opus': 'opus',
  'audio/wav': 'wav',
  'audio/x-wav': 'wav',
  'audio/wave': 'wav',
};

const _text = <String, String>{
  'application/epub+zip': 'epub',
  'application/x-mobipocket-ebook': 'mobi',
  'application/vnd.amazon.ebook': 'mobi',
  'application/vnd.amazon.mobi8-ebook': 'mobi',
  'text/plain': 'txt',
};
