/// Reads embedded tags, chapters and cover art from audio files.
///
/// The interface lives here so the import pipeline stays pure Dart. The real
/// implementation uses a platform-agnostic tag package and lives in `app/`;
/// tests use a fake.
library;

import 'dart:typed_data';

/// Audio containers and codecs the library can import.
enum AudioFormat {
  mp3,
  m4a,
  m4b,
  opus,
  flac,
  wav,
  aac;

  /// The format for a file name or a bare extension, or null when the
  /// extension is not supported.
  ///
  /// The text after the last dot is used, so `Book.M4B`, `.m4b` and `m4b`
  /// all give [m4b]. `.mp4` is not supported and gives null, as does an
  /// extension-less name.
  static AudioFormat? fromExtension(String fileNameOrExtension) {
    final dot = fileNameOrExtension.lastIndexOf('.');
    final extension =
        (dot < 0 ? fileNameOrExtension : fileNameOrExtension.substring(dot + 1))
            .toLowerCase();
    for (final format in values) {
      if (format.name == extension) return format;
    }
    return null;
  }
}

/// A chapter marker embedded in the file.
final class EmbeddedChapter {
  const EmbeddedChapter({
    required this.title,
    required this.start,
    required this.end,
  });

  /// Chapter title as stored in the file.
  final String title;

  /// Offset of the chapter start from the beginning of the file.
  final Duration start;

  /// Offset of the chapter end from the beginning of the file.
  final Duration end;

  @override
  bool operator ==(Object other) =>
      other is EmbeddedChapter &&
      other.title == title &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(title, start, end);

  @override
  String toString() => 'EmbeddedChapter($title, $start-$end)';
}

/// Cover art bytes as stored in the file, with their media type.
final class CoverImage {
  CoverImage({required Uint8List bytes, required this.mimeType})
    : bytes = Uint8List.fromList(bytes);

  /// Encoded image bytes (for example JPEG or PNG).
  final Uint8List bytes;

  /// Media type such as `image/jpeg`.
  final String mimeType;

  @override
  bool operator ==(Object other) {
    if (other is! CoverImage || other.mimeType != mimeType) return false;
    if (other.bytes.length != bytes.length) return false;
    for (var i = 0; i < bytes.length; i++) {
      if (other.bytes[i] != bytes[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(mimeType, bytes.length);

  @override
  String toString() => 'CoverImage($mimeType, ${bytes.length} bytes)';
}

/// What the reader found in one audio file. Absent tags are null (or an
/// empty [chapters] list); the importer decides the fallbacks.
final class AudioMetadata {
  AudioMetadata({
    required this.format,
    required this.duration,
    this.title,
    this.author,
    this.narrator,
    this.album,
    this.series,
    this.seriesNumber,
    this.isbn,
    this.trackNumber,
    this.discNumber,
    this.year,
    List<EmbeddedChapter> chapters = const [],
    this.cover,
  }) : chapters = List.unmodifiable(chapters);

  /// Container or codec of the file.
  final AudioFormat format;

  /// Total playing time of the file.
  final Duration duration;

  /// Title tag.
  final String? title;

  /// Author tag (artist).
  final String? author;

  /// Narrator tag (composer or narrator, depending on the file).
  final String? narrator;

  /// Album tag.
  final String? album;

  /// Series tag, when the file carries one.
  final String? series;

  /// The book's place in [series] as written (`2`, `0.5`), when the file
  /// carries one.
  final String? seriesNumber;

  /// The ISBN tag as written (not checked); the details code normalizes it.
  final String? isbn;

  /// Track number within the album.
  final int? trackNumber;

  /// Disc number within the album.
  final int? discNumber;

  /// Release year.
  final int? year;

  /// Chapter markers in playing order; empty when the file has none.
  final List<EmbeddedChapter> chapters;

  /// Embedded cover art, or null.
  final CoverImage? cover;

  @override
  bool operator ==(Object other) {
    if (other is! AudioMetadata) return false;
    if (other.chapters.length != chapters.length) return false;
    for (var i = 0; i < chapters.length; i++) {
      if (other.chapters[i] != chapters[i]) return false;
    }
    return other.format == format &&
        other.duration == duration &&
        other.title == title &&
        other.author == author &&
        other.narrator == narrator &&
        other.album == album &&
        other.series == series &&
        other.seriesNumber == seriesNumber &&
        other.isbn == isbn &&
        other.trackNumber == trackNumber &&
        other.discNumber == discNumber &&
        other.year == year &&
        other.cover == cover;
  }

  @override
  int get hashCode => Object.hash(
    format,
    duration,
    title,
    author,
    narrator,
    album,
    series,
    seriesNumber,
    isbn,
    trackNumber,
    discNumber,
    year,
    Object.hashAll(chapters),
    cover,
  );

  @override
  String toString() =>
      'AudioMetadata(${format.name}, title: $title, author: $author, '
      'duration: $duration, chapters: ${chapters.length})';
}

/// Why a file could not be read.
enum MetadataReadErrorKind {
  /// The extension is not one of [AudioFormat].
  unsupportedFormat,

  /// The file exists but its bytes are not a readable audio file.
  corruptFile,

  /// No file at the given path.
  fileNotFound,
}

/// Thrown by [MetadataReader.read] when a file cannot be read.
final class MetadataReadException implements Exception {
  const MetadataReadException(this.kind, this.message);

  /// Machine-readable reason.
  final MetadataReadErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  @override
  String toString() => 'MetadataReadException(${kind.name}): $message';
}

/// Reads [AudioMetadata] from an audio file.
abstract interface class MetadataReader {
  /// Metadata of the file at [location] (an absolute path).
  ///
  /// The format is [format] when given, otherwise it comes from the
  /// location's extension. Callers pass it for files whose location has no
  /// usable extension, such as a linked document read through a descriptor,
  /// whose format comes from its display name.
  ///
  /// Throws [MetadataReadException] when the file cannot be read.
  Future<AudioMetadata> read(String location, {AudioFormat? format});
}
