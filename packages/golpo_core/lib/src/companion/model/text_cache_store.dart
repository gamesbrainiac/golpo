/// Reads and writes the per-chapter text cache through an
/// [ImportFileSystem] (add-companion-texts design D7). Pure Dart; the
/// `dart:io` implementation of the file system is wired by the app.
library;

import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../ingest/limits.dart';
import 'block_normaliser.dart';
import 'bounded_parallel.dart';
import 'text_cache_codec.dart';
import 'text_model.dart';

/// Why a cache has to be rebuilt from the stored original.
enum TextCacheRebuildReason {
  /// No manifest or a chapter file is missing or unreadable.
  missing,

  /// Built by another converter version (or another cache layout).
  versionMismatch,

  /// A file does not decode, or disagrees with the manifest.
  corrupt,
}

/// What opening a cache gave.
sealed class TextCacheOpen {
  const TextCacheOpen();
}

/// A usable cache built by the current converter version.
final class TextCacheReady extends TextCacheOpen {
  const TextCacheReady(this.manifest);

  final TextManifest manifest;
}

/// The caller must reconvert the original and write the cache again. This is
/// a result, never an exception, so the reader can show "Preparing" instead
/// of failing.
final class TextCacheRebuildNeeded extends TextCacheOpen {
  const TextCacheRebuildNeeded(this.reason, [this.detail = '']);

  final TextCacheRebuildReason reason;

  /// For logs, never shown.
  final String detail;
}

/// What reading one chapter gave.
sealed class TextChapterRead {
  const TextChapterRead();
}

final class TextChapterReady extends TextChapterRead {
  const TextChapterReady(this.chapter);

  final TextChapter chapter;
}

/// The chapter file is missing or corrupt: rebuild the cache.
final class TextChapterRebuildNeeded extends TextChapterRead {
  const TextChapterRebuildNeeded(this.reason, [this.detail = '']);

  final TextCacheRebuildReason reason;
  final String detail;
}

/// A text's cache directory (`Texts/<id>/chapters`): `manifest.json` and one
/// `<n>.json` per chapter, `n` the chapter's index. File names come from
/// numbers only, never from text content. The manifest is written last, so a
/// directory that has one holds a complete cache.
final class TextCacheStore {
  const TextCacheStore(this.fileSystem, this.directory);

  final ImportFileSystem fileSystem;

  /// Absolute path of the cache directory.
  final String directory;

  static const manifestName = 'manifest.json';

  /// Chapter files in flight at once.
  static const _parallelWrites = 8;
  static const _chunk = 64 * 1024;

  /// The file name of chapter [index].
  static String chapterFileName(int index) {
    if (index < 0) throw ArgumentError.value(index, 'index');
    return '$index.json';
  }

  /// Writes [document] atomically per file (temp file, then rename), chapters
  /// first and the manifest last, and removes chapter files of an older,
  /// longer cache. Throws [ImportIoException] for storage failures and
  /// [ArgumentError] for a document that breaks the model's rules (ids,
  /// limits), which is a converter bug.
  ///
  /// Every block passes through [normaliseTextDocument] first (task 2.27):
  /// this is the one place the EPUB, MOBI and TXT converters all write
  /// through, so no converter can cache a block over the per-block limits.
  Future<void> write(TextDocument original) async {
    final document = normaliseTextDocument(original);
    _validate(document);
    await fileSystem.createDirectory(directory, recursive: true);
    await fileSystem.delete(_path(manifestName));
    final manifest = document.manifest;
    final chapterBytes = <List<int>>[];
    for (final c in document.chapters) {
      final bytes = encodeTextChapter(c);
      if (bytes.length > CompanionTextLimits.maxChapterFileBytes) {
        throw ArgumentError('chapter "${c.id}" is too large to cache');
      }
      chapterBytes.add(bytes);
    }
    // Chapter files are written a few at a time and without a flush each:
    // the cache is derived data, the original is flushed when it is copied,
    // and a chapter file torn by a power cut fails to decode or disagrees
    // with the manifest, which reads as "rebuild" (see [readChapter]). The
    // manifest, written last, is flushed.
    await forEachBounded(
      Iterable<int>.generate(chapterBytes.length),
      _parallelWrites,
      (i) => _writeAtomic(chapterFileName(i), chapterBytes[i], flush: false),
    );
    final keep = {
      manifestName,
      for (var i = 0; i < chapterBytes.length; i++) chapterFileName(i),
    };
    for (final name in await fileSystem.list(directory)) {
      if (_isCacheFile(name) && !keep.contains(name)) {
        await fileSystem.delete(_path(name));
      }
    }
    await _writeAtomic(manifestName, encodeTextManifest(manifest));
  }

  /// Opens the cache for [currentVersion]. Never throws: every problem is a
  /// [TextCacheRebuildNeeded].
  Future<TextCacheOpen> open({required int currentVersion}) async {
    final bytes = await _read(manifestName);
    if (bytes == null) {
      return const TextCacheRebuildNeeded(TextCacheRebuildReason.missing);
    }
    final TextManifest manifest;
    try {
      manifest = decodeTextManifest(bytes);
    } on TextCacheFormatException catch (e) {
      // A manifest of another layout is a version problem, not corruption.
      final mismatch = e.message.startsWith('unsupported cache format');
      return TextCacheRebuildNeeded(
        mismatch
            ? TextCacheRebuildReason.versionMismatch
            : TextCacheRebuildReason.corrupt,
        e.message,
      );
    }
    if (manifest.converterVersion != currentVersion) {
      return TextCacheRebuildNeeded(
        TextCacheRebuildReason.versionMismatch,
        'cache ${manifest.converterVersion}, converter $currentVersion',
      );
    }
    return TextCacheReady(manifest);
  }

  /// Reads chapter [index] of the cache described by [manifest]. Never
  /// throws; a missing or corrupt file, or one that disagrees with the
  /// manifest, is a [TextChapterRebuildNeeded].
  Future<TextChapterRead> readChapter(TextManifest manifest, int index) async {
    if (index < 0 || index >= manifest.chapters.length) {
      return const TextChapterRebuildNeeded(
        TextCacheRebuildReason.corrupt,
        'no such chapter',
      );
    }
    final bytes = await _read(chapterFileName(index));
    if (bytes == null) {
      return TextChapterRebuildNeeded(
        TextCacheRebuildReason.missing,
        'chapter $index',
      );
    }
    try {
      final chapter = decodeTextChapter(bytes);
      final ref = manifest.chapters[index];
      if (chapter.id != ref.id || chapter.blocks.length != ref.blockCount) {
        return TextChapterRebuildNeeded(
          TextCacheRebuildReason.corrupt,
          'chapter $index disagrees with the manifest',
        );
      }
      // A block over the per-block limits was not written by the current
      // converters (an older cache or a tampered one): rebuild, so the
      // reader never lays it out (task 2.27).
      if (!identical(normaliseChapter(chapter), chapter)) {
        return TextChapterRebuildNeeded(
          TextCacheRebuildReason.corrupt,
          'chapter $index has a block over the per-block limits',
        );
      }
      return TextChapterReady(chapter);
    } on TextCacheFormatException catch (e) {
      return TextChapterRebuildNeeded(
        TextCacheRebuildReason.corrupt,
        'chapter $index: ${e.message}',
      );
    }
  }

  /// Removes the manifest and chapter files (the images are left to the
  /// caller that owns them), so the next [open] asks for a rebuild.
  Future<void> invalidate() async {
    for (final name in await fileSystem.list(directory)) {
      if (_isCacheFile(name)) await fileSystem.delete(_path(name));
    }
  }

  static final RegExp _chapterFile = RegExp(r'^\d{1,9}\.json(\.tmp)?$');

  static bool _isCacheFile(String name) =>
      name == manifestName ||
      name == '$manifestName.tmp' ||
      _chapterFile.hasMatch(name);

  String _path(String name) => '$directory/$name';

  void _validate(TextDocument d) {
    if (d.chapters.length > CompanionTextLimits.maxTextChapters) {
      throw ArgumentError('too many chapters');
    }
    final ids = <String>{};
    for (final c in d.chapters) {
      if (!ids.add(c.id)) throw ArgumentError('duplicate chapter id ${c.id}');
    }
    // The decoder is the one definition of what is valid: a document that
    // does not survive it would be reported corrupt on every open.
    try {
      decodeTextManifest(encodeTextManifest(d.manifest));
      for (final c in d.chapters) {
        decodeTextChapter(encodeTextChapter(c));
      }
    } on TextCacheFormatException catch (e) {
      throw ArgumentError('document breaks the model rules: ${e.message}');
    }
  }

  Future<List<int>?> _read(String name) async {
    final path = _path(name);
    try {
      final info = await fileSystem.stat(path);
      if (info == null || !info.isFile) return null;
      if (info.sizeBytes > CompanionTextLimits.maxChapterFileBytes) {
        // Over the limit: not a cache file this build wrote.
        return Uint8List(0);
      }
      final reader = await fileSystem.openRead(path);
      try {
        final out = BytesBuilder(copy: false);
        final buffer = Uint8List(_chunk);
        while (true) {
          final n = await reader.readInto(buffer, buffer.length);
          if (n == 0) break;
          out.add(Uint8List.fromList(buffer.sublist(0, n)));
          if (out.length > CompanionTextLimits.maxChapterFileBytes) {
            return Uint8List(0);
          }
        }
        return out.takeBytes();
      } finally {
        await reader.close();
      }
    } on ImportIoException {
      return null;
    }
  }

  Future<void> _writeAtomic(
    String name,
    List<int> bytes, {
    bool flush = true,
  }) async {
    final temp = _path('$name.tmp');
    await fileSystem.delete(temp);
    final writer = await fileSystem.createWrite(temp);
    try {
      final data = Uint8List.fromList(bytes);
      for (var i = 0; i < data.length; i += _chunk) {
        final end = i + _chunk < data.length ? i + _chunk : data.length;
        final slice = Uint8List.sublistView(data, i, end);
        await writer.write(slice, slice.length);
      }
      if (flush) await writer.flush();
    } on Object {
      await writer.close();
      await fileSystem.delete(temp);
      rethrow;
    }
    await writer.close();
    try {
      await fileSystem.rename(temp, _path(name));
    } on ImportIoException catch (e) {
      if (e.kind != ImportIoErrorKind.alreadyExists) {
        await fileSystem.delete(temp);
        rethrow;
      }
      await fileSystem.delete(_path(name));
      await fileSystem.rename(temp, _path(name));
    }
  }
}
