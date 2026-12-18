/// What the local file server hands to a Cast receiver (add-playback task
/// 7.10; design decision 16): the files of one session, the formats the
/// receiver can play, and the [DecryptingSource] that decrypted downloads are
/// read through.
library;

/// Random-access reads of a decrypted download's bytes, so the file server can
/// serve range requests from a protected file without writing it out in the
/// clear (design decision 16).
///
/// The real implementations come from the downloads change: AES-CTR files
/// decrypt from any block offset; AES-GCM files are decrypted once to a
/// session temp file in the app cache, which [close] wipes. Tests use
/// `FakeDecryptingSource` from `package:golpo_core/playback/testing.dart`.
///
/// Contract:
///
/// - [length] is the number of decrypted bytes and does not change while the
///   source is open.
/// - [read] yields exactly the decrypted bytes from [start] (inclusive) to
///   [end] (exclusive), in order, for `0 <= start <= end <= length`. Several
///   reads may run at the same time.
/// - [close] is called once, when the Cast session that served the source
///   ends; after it no [read] is made. It releases every resource and wipes
///   any decrypted temp copy.
abstract interface class DecryptingSource {
  /// The number of decrypted bytes.
  int get length;

  /// The decrypted bytes from [start] to [end] (exclusive).
  Stream<List<int>> read(int start, int end);

  /// Releases the source and wipes any decrypted copy.
  Future<void> close();
}

/// One file of a Cast session, served at index `n` of the session's list.
///
/// [fileName] is used for the format check and the `Content-Type` only; the
/// server never derives a path from a request.
sealed class CastMedia {
  const CastMedia();

  /// The file name the format is read from (its extension).
  String get fileName;
}

/// A file in the clear on the device, served from [path].
final class CastFileMedia extends CastMedia {
  /// Creates media for the local file at [path].
  const CastFileMedia(this.path);

  /// The absolute path of the file.
  final String path;

  @override
  String get fileName {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    return slash < 0 ? path : path.substring(slash + 1);
  }
}

/// A decrypted download, read through [source].
final class CastDecryptedMedia extends CastMedia {
  /// Creates media for the decrypted download [source] named [fileName].
  const CastDecryptedMedia({required this.source, required this.fileName});

  /// Where the decrypted bytes come from.
  final DecryptingSource source;

  @override
  final String fileName;
}

/// The audio formats a receiver can play, by file extension, with the
/// `Content-Type` each is served with.
final class CastReceiverFormats {
  /// Creates a format table from lower-case extensions to content types.
  const CastReceiverFormats(this.contentTypes);

  /// The Default Media Receiver (design decision 16): MP3, AAC, M4A and M4B,
  /// FLAC, WAV, Ogg and Opus.
  static const defaultMediaReceiver = CastReceiverFormats({
    'mp3': 'audio/mpeg',
    'aac': 'audio/aac',
    'm4a': 'audio/mp4',
    'm4b': 'audio/mp4',
    'flac': 'audio/flac',
    'wav': 'audio/wav',
    'ogg': 'audio/ogg',
    'oga': 'audio/ogg',
    'opus': 'audio/ogg',
  });

  /// Lower-case extension to content type.
  final Map<String, String> contentTypes;

  /// The content type [fileName] is served with, or null when the receiver
  /// cannot play its format.
  String? contentTypeOf(String fileName) =>
      contentTypes[extensionOf(fileName).toLowerCase()];

  /// The extension of [fileName] (the text after the last dot), or an empty
  /// string when it has none.
  static String extensionOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot + 1);
  }
}

/// Thrown before a Cast session starts when one of its files has a format
/// the receiver cannot play. Nothing is served and no port is opened.
final class UnsupportedCastFormat implements Exception {
  /// Creates the error for [fileName].
  UnsupportedCastFormat(this.fileName)
    : format = _formatName(CastReceiverFormats.extensionOf(fileName));

  /// The file that cannot be played.
  final String fileName;

  /// The format's name for the message ("WMA", or "unknown" without an
  /// extension).
  final String format;

  static String _formatName(String extension) =>
      extension.isEmpty ? 'unknown' : extension.toUpperCase();

  @override
  String toString() =>
      'UnsupportedCastFormat: the receiver cannot play $format';
}
