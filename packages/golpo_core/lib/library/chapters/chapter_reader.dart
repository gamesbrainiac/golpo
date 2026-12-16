/// Reads embedded chapter markers from audio files, in pure Dart.
///
/// Supported: MP4 (m4a, m4b) QuickTime chapter text tracks and Nero `chpl`
/// atoms (the chapter track wins when both exist), ID3v2.3 and ID3v2.4
/// `CHAP` frames with `CTOC` tables of contents (MP3), and
/// `CHAPTERnnn` / `CHAPTERnnnNAME` Vorbis comments (FLAC and Ogg Opus). WAV
/// and raw AAC files have no chapters.
///
/// All reads are bounded random-access reads of the parts that hold chapter
/// data; a file is never loaded whole. Every file is treated as hostile:
/// lengths are checked against the file, loops are bounded, and malformed
/// chapter data gives no chapters instead of an error.
library;

import 'dart:io';

import '../metadata_reader.dart';
import 'byte_source.dart';
import 'id3_chapters.dart';
import 'mp4_chapters.dart';
import 'raw_chapter.dart';
import 'vorbis_chapters.dart';

export 'raw_chapter.dart' show RawChapter, maxChapters, maxTitleLength;

/// The chapters of the [format] file at [absolutePath], normalised against
/// the file's [duration] (see [normaliseChapters]). Empty when the file has
/// no chapters or its chapter data cannot be read; never throws.
List<EmbeddedChapter> readEmbeddedChapters(
  String absolutePath,
  AudioFormat format,
  Duration duration,
) {
  RandomAccessFile? file;
  try {
    file = File(absolutePath).openSync();
    return readEmbeddedChaptersFrom(FileByteSource(file), format, duration);
  } on Object {
    // Chapters are optional: unreadable chapter data must not fail an import.
    return const [];
  } finally {
    try {
      file?.closeSync();
    } on FileSystemException {
      // Nothing more to do with a handle that will not close.
    }
  }
}

/// The chapters of the [format] file behind [src] (for example a descriptor
/// read in place), normalised against [duration] like
/// [readEmbeddedChapters]. Empty when the chapter data cannot be read; never
/// throws.
List<EmbeddedChapter> readEmbeddedChaptersFrom(
  ByteSource src,
  AudioFormat format,
  Duration duration,
) {
  try {
    return normaliseChapters(readRawChapters(src, format), duration);
  } on Object {
    // Chapters are optional: unreadable chapter data must not fail an import.
    return const [];
  }
}

/// The chapters [format] declares in [src], unsorted and unchecked. Throws
/// on malformed data; [readEmbeddedChapters] is the safe entry point.
List<RawChapter> readRawChapters(ByteSource src, AudioFormat format) =>
    switch (format) {
      AudioFormat.m4a || AudioFormat.m4b => readMp4Chapters(src),
      AudioFormat.mp3 => readId3Chapters(src),
      AudioFormat.flac => readFlacChapters(src),
      AudioFormat.opus => readOpusChapters(src),
      AudioFormat.wav || AudioFormat.aac => const [],
    };

/// Turns declared chapters into the file's chapter list:
///
/// * chapters starting at or after [duration] are dropped, and a file with
///   no duration has no chapters;
/// * chapters are sorted by start (stable, so equal starts keep their
///   declared order) and a chapter starting at the same time as the one
///   before it is dropped;
/// * at most [maxChapters] are kept;
/// * titles lose control characters and surrounding space and are cut to
///   [maxTitleLength] characters; a title that is then empty, or that was
///   not valid text, becomes "Chapter N" (N counting from 1 in the result);
/// * each chapter ends where the next starts, the last at [duration].
///
/// A first chapter that starts after 0 is kept as declared; the playback
/// timeline extends it to the start of the file.
List<EmbeddedChapter> normaliseChapters(
  List<RawChapter> raw,
  Duration duration,
) {
  final total = duration.inMilliseconds;
  if (total <= 0) return const [];
  final kept = [
    for (final c in raw)
      if (c.startMs >= 0 && c.startMs < total) c,
  ];
  _stableSortByStart(kept);
  final unique = <RawChapter>[];
  for (final c in kept) {
    if (unique.isNotEmpty && unique.last.startMs == c.startMs) continue;
    unique.add(c);
    if (unique.length >= maxChapters) break;
  }
  return [
    for (var i = 0; i < unique.length; i++)
      EmbeddedChapter(
        title: _title(unique[i].title) ?? 'Chapter ${i + 1}',
        start: Duration(milliseconds: unique[i].startMs),
        end: Duration(
          milliseconds: i + 1 < unique.length ? unique[i + 1].startMs : total,
        ),
      ),
  ];
}

void _stableSortByStart(List<RawChapter> chapters) {
  final indexed = [for (var i = 0; i < chapters.length; i++) (i, chapters[i])]
    ..sort((a, b) {
      final byStart = a.$2.startMs.compareTo(b.$2.startMs);
      return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
    });
  for (var i = 0; i < indexed.length; i++) {
    chapters[i] = indexed[i].$2;
  }
}

final _controls = RegExp(r'[\u0000-\u001F\u007F-\u009F]');

/// The cleaned title, or null when it is empty or not valid text.
String? _title(String title) {
  if (title.contains('\u{FFFD}') || _hasLoneSurrogate(title)) return null;
  var cleaned = title.replaceAll(_controls, ' ').trim();
  if (cleaned.isEmpty) return null;
  final runes = cleaned.runes;
  if (runes.length > maxTitleLength) {
    cleaned = String.fromCharCodes(runes.take(maxTitleLength)).trimRight();
  }
  return cleaned;
}

bool _hasLoneSurrogate(String s) {
  for (var i = 0; i < s.length; i++) {
    final u = s.codeUnitAt(i);
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 >= s.length) return true;
      final next = s.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i++;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      return true;
    }
  }
  return false;
}
