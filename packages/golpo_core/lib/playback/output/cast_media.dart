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

/// Which format a linked document has, by what its provider says of it
/// (add-playback task 7.26). Its address says nothing: it is an identifier,
/// and most providers put no file name in it. Nothing here is a guess: what is
/// not said, or said in two ways, has no format.
abstract final class DocumentFormat {
  /// The lower-case extension of the audio format that [displayName] or
  /// [mimeType] names, or an empty string when neither does or when they
  /// contradict each other.
  ///
  /// - A name counts by its extension, and only by one of an audio format: the
  ///   end of "Chapter 1. Loomings" is no extension, and it must not be shown
  ///   as one.
  /// - A MIME type that only says "a file" or "some audio" says nothing. Any
  ///   other one that is not the type of the named format contradicts it.
  /// - A format the receiver cannot play is returned too ("wma"), so the
  ///   message can name it.
  static String of({String? displayName, String? mimeType}) {
    final named = extensionIn(displayName ?? '');
    final type = (mimeType ?? '').split(';').first.trim().toLowerCase();
    if (type.isEmpty || _unspecific.contains(type)) return named;
    final typed = _byMimeType[type] ?? '';
    if (named.isEmpty) return typed;
    if (typed.isEmpty) return '';
    return _typeOf(named) == _typeOf(typed) ? named : '';
  }

  /// The lower-case extension of [text] when it is one of an audio format,
  /// else an empty string.
  static String extensionIn(String text) {
    final extension = CastReceiverFormats.extensionOf(text).toLowerCase();
    return _typeOf(extension) == null ? '' : extension;
  }

  static String? _typeOf(String extension) =>
      CastReceiverFormats.defaultMediaReceiver.contentTypes[extension] ??
      _notPlayed[extension];

  /// Audio formats a receiver does not play, known only so that the message
  /// can name them.
  static const _notPlayed = {
    'aif': 'audio/aiff',
    'aiff': 'audio/aiff',
    'amr': 'audio/amr',
    'mka': 'audio/x-matroska',
    'mp4': 'video/mp4',
    'wma': 'audio/x-ms-wma',
  };

  static const _unspecific = {
    '*/*',
    'application/octet-stream',
    'audio/*',
    'binary/octet-stream',
  };

  /// The MIME types providers use, each with an extension of its format.
  static const _byMimeType = {
    'application/ogg': 'ogg',
    'audio/aac': 'aac',
    'audio/aac-adts': 'aac',
    'audio/aacp': 'aac',
    'audio/aiff': 'aiff',
    'audio/amr': 'amr',
    'audio/flac': 'flac',
    'audio/m4a': 'm4a',
    'audio/m4b': 'm4b',
    'audio/mp3': 'mp3',
    'audio/mp4': 'm4a',
    'audio/mpeg': 'mp3',
    'audio/mpeg3': 'mp3',
    'audio/ogg': 'ogg',
    'audio/opus': 'opus',
    'audio/vnd.wave': 'wav',
    'audio/wav': 'wav',
    'audio/wave': 'wav',
    'audio/x-aac': 'aac',
    'audio/x-aiff': 'aiff',
    'audio/x-flac': 'flac',
    'audio/x-m4a': 'm4a',
    'audio/x-m4b': 'm4b',
    'audio/x-matroska': 'mka',
    'audio/x-ms-wma': 'wma',
    'audio/x-wav': 'wav',
    'video/mp4': 'mp4',
  };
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
