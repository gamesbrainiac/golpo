/// Pure Dart [MetadataReader] built on `audio_metadata_reader`.
library;

import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' as tags;

import 'chapters/byte_source.dart';
import 'chapters/chapter_reader.dart';
import 'cover_reencoder.dart';
import 'metadata_reader.dart';
import 'mp4_text_tags.dart';
import 'stream_duration.dart';

/// Reads [AudioMetadata] from mp3, m4a, m4b, opus, flac, wav and aac files.
///
/// Tags, covers and (for m4a, m4b, opus, flac and wav) durations come from
/// `audio_metadata_reader`, which reads through a 16 KB buffer with random
/// access, so a file is never loaded whole. The only large allocation is an
/// embedded picture, which is read at the size its tag declares and then
/// bounded by [reencodeCover]. MP3 and raw ADTS AAC durations are measured
/// from the frame headers by this library instead.
///
/// Author is the artist tag, falling back to the album artist. Narrator is
/// the composer tag where the container has one. Text that is empty or not
/// valid in its declared encoding is reported as absent, and a file whose tags
/// cannot be read at all but whose audio can still be measured is returned
/// without tags rather than rejected. Chapters come from
/// [readEmbeddedChapters]; unreadable chapter data gives no chapters.
///
/// All reads are synchronous file I/O; call [read] from a background isolate
/// when importing large files.
final class TagMetadataReader implements MetadataReader {
  const TagMetadataReader();

  @override
  Future<AudioMetadata> read(String location, {AudioFormat? format}) async =>
      readSync(location, format: format);

  /// Synchronous form of [read].
  AudioMetadata readSync(String absolutePath, {AudioFormat? format}) {
    final file = File(absolutePath);
    if (!file.existsSync()) {
      throw MetadataReadException(
        MetadataReadErrorKind.fileNotFound,
        'no file at $absolutePath',
      );
    }
    final resolved = format ?? AudioFormat.fromExtension(absolutePath);
    if (resolved == null) {
      throw MetadataReadException(
        MetadataReadErrorKind.unsupportedFormat,
        'unsupported file type: $absolutePath',
      );
    }
    return readFileSync(file, resolved);
  }

  /// Metadata of the [format] file [file], which must exist. Reads only
  /// through `File.openSync` and the opened [RandomAccessFile], so it also
  /// works over a descriptor adapter whose path has no extension.
  AudioMetadata readFileSync(File file, AudioFormat format) {
    final name = file.path;
    try {
      final tag = _readTag(file);
      final duration = _duration(file, format, tag);
      if (duration == null || duration <= Duration.zero) {
        throw MetadataReadException(
          MetadataReadErrorKind.corruptFile,
          'no playable audio found in $name',
        );
      }
      final chapters = _chapters(file, format, duration);
      return _build(file, format, duration, tag, chapters);
    } on MetadataReadException {
      rethrow;
    } on FileSystemException catch (e) {
      throw MetadataReadException(
        MetadataReadErrorKind.corruptFile,
        'cannot read $name: ${e.message}',
      );
    } on Object catch (e) {
      throw MetadataReadException(
        MetadataReadErrorKind.corruptFile,
        'cannot parse $name: $e',
      );
    }
  }

  /// Chapters read through [file]; see [readEmbeddedChapters].
  List<EmbeddedChapter> _chapters(
    File file,
    AudioFormat format,
    Duration duration,
  ) {
    RandomAccessFile? handle;
    try {
      handle = file.openSync();
      return readEmbeddedChaptersFrom(FileByteSource(handle), format, duration);
    } on Object {
      // Chapters are optional: unreadable chapter data must not fail a read.
      return const [];
    } finally {
      try {
        handle?.closeSync();
      } on FileSystemException {
        // Nothing more to do with a handle that will not close.
      }
    }
  }

  /// The parsed tag, or null when the tags cannot be parsed. A failed picture
  /// parse retries without pictures so the text tags survive.
  Object? _readTag(File file) {
    try {
      return tags.readAllMetadata(file, getImage: true);
    } on Object {
      try {
        return tags.readAllMetadata(file, getImage: false);
      } on Object {
        return null;
      }
    }
  }

  Duration? _duration(File file, AudioFormat format, Object? tag) {
    final measured = switch (tag) {
      tags.Mp3Metadata() => _measure(file, mp3Duration),
      _ when format == AudioFormat.aac => _measure(file, adtsDuration),
      null when format == AudioFormat.mp3 => _measure(file, mp3Duration),
      null => null,
      tags.Mp4Metadata(:final duration) => duration,
      tags.VorbisMetadata(:final duration) => duration,
      tags.RiffMetadata(:final duration) => duration,
      tags.ApeMetadata(:final duration) => duration,
      _ => null,
    };
    return measured;
  }

  Duration? _measure(File file, Duration? Function(RandomAccessFile) measure) {
    final handle = file.openSync();
    try {
      return measure(handle);
    } finally {
      handle.closeSync();
    }
  }

  /// The narrator, series and ISBN of an MP4 file; none when unreadable.
  Mp4TextTags _mp4Tags(File file) {
    RandomAccessFile? handle;
    try {
      handle = file.openSync();
      return readMp4TextTags(FileByteSource(handle));
    } on Object {
      return const Mp4TextTags();
    } finally {
      try {
        handle?.closeSync();
      } on FileSystemException {
        // Nothing more to do with a handle that will not close.
      }
    }
  }

  AudioMetadata _build(
    File file,
    AudioFormat format,
    Duration duration,
    Object? tag,
    List<EmbeddedChapter> chapters,
  ) {
    switch (tag) {
      case final tags.Mp3Metadata m:
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
          title: _text(m.songName),
          author:
              _text(m.leadPerformer) ??
              _text(m.bandOrOrchestra) ??
              _text(m.originalArtist),
          narrator: _text(m.composer),
          series: _custom(m.customMetadata, _seriesKeys),
          seriesNumber: _custom(m.customMetadata, _seriesNumberKeys),
          isbn: _custom(m.customMetadata, const ['isbn']),
          album: _text(m.album),
          trackNumber: _positive(m.trackNumber),
          discNumber: _positive(m.discNumber),
          year: _year(m.year ?? m.originalReleaseYear),
          cover: _cover(m.pictures),
        );
      case final tags.Mp4Metadata m:
        final extra = _mp4Tags(file);
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
          title: _text(m.title),
          author: _text(m.artist),
          narrator: _text(extra.narrator),
          series: _text(extra.series),
          seriesNumber: _text(extra.seriesNumber),
          isbn: _text(extra.isbn),
          album: _text(m.album),
          trackNumber: _positive(m.trackNumber),
          discNumber: _positive(m.discNumber),
          year: _year(m.year?.year),
          cover: _cover([?m.picture]),
        );
      case final tags.VorbisMetadata m:
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
          title: _first(m.title),
          author: _first(m.artist) ?? _first(m.albumArtist),
          narrator: _first(m.composer),
          album: _first(m.album),
          trackNumber: _positive(m.trackNumber.firstOrNull),
          discNumber: _positive(m.discNumber),
          year: _year(m.date.firstOrNull?.year),
          cover: _cover(m.pictures),
        );
      case final tags.RiffMetadata m:
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
          title: _text(m.title),
          author: _text(m.artist),
          album: _text(m.album),
          // ffmpeg and some taggers write the track as IPRT.
          trackNumber: _positive(
            m.trackNumber ??
                int.tryParse(m.unknowns['IPRT'] ?? '') ??
                int.tryParse(m.unknowns['ITRK'] ?? ''),
          ),
          year: _year(m.year?.year),
          cover: _cover(m.pictures),
        );
      case final tags.ApeMetadata m:
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
          title: _text(m.title),
          author: _text(m.artist) ?? _text(m.albumArtist),
          narrator: _text(m.composer),
          album: _text(m.album),
          trackNumber: _positive(m.trackNumber),
          discNumber: _positive(m.discNumber),
          year: _year(m.date?.year),
          cover: _cover(m.pictures),
        );
      default:
        return AudioMetadata(
          format: format,
          duration: duration,
          chapters: chapters,
        );
    }
  }

  CoverImage? _cover(List<tags.Picture> pictures) {
    if (pictures.isEmpty) return null;
    final ordered = [
      ...pictures.where((p) => p.pictureType == tags.PictureType.coverFront),
      ...pictures.where((p) => p.pictureType != tags.PictureType.coverFront),
    ];
    for (final picture in ordered.take(3)) {
      final cover = reencodeCover(picture.bytes);
      if (cover != null) return cover;
    }
    return null;
  }

  static const _seriesKeys = ['series'];
  static const _seriesNumberKeys = [
    'series-part',
    'series_part',
    'seriespart',
    'series-number',
  ];

  /// The first custom (`TXXX`) frame whose description is one of [keys],
  /// compared without case.
  static String? _custom(Map<String, String> custom, List<String> keys) {
    for (final key in keys) {
      for (final entry in custom.entries) {
        if (entry.key.toLowerCase().trim() != key) continue;
        final text = _text(entry.value);
        if (text != null) return text;
      }
    }
    return null;
  }

  static String? _first(List<String> values) {
    for (final value in values) {
      final text = _text(value);
      if (text != null) return text;
    }
    return null;
  }

  /// Trimmed text, or null when empty or containing characters that could not
  /// be decoded (U+FFFD) or control characters.
  static String? _text(String? value) {
    if (value == null) return null;
    if (value.contains('\u{FFFD}')) return null;
    final cleaned = value
        .replaceAll(RegExp(r'[\u0000-\u0008\u000B-\u001F\u007F]'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static int? _positive(int? value) =>
      value != null && value > 0 ? value : null;

  static int? _year(int? value) =>
      value != null && value >= 1 && value <= 9999 ? value : null;
}
