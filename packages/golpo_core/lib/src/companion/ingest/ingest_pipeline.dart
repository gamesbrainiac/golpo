/// The cancellable companion text ingest pipeline (add-companion-texts task
/// 1.7, design D2 "Ingestion pipeline as a cancellable isolate job", D1 for
/// the storage layout, spec "Validation of every text file" and "Storage
/// accounting").
///
/// [TextIngestPipeline.start] checks the size and the free space, has a
/// [TextIngestWorker] (a worker isolate in the app) copy the source into a
/// staging directory, sniff, validate and convert it, then commits: the
/// files move to `Texts/<text id>/` and the caller's [TextIngestCommit]
/// writes the rows. Every failure, refusal or cancel before the commit
/// returns deletes the staging directory and leaves nothing committed.
///
/// Follows the audiobook import pipeline (add-library 1.3 and 1.4): the same
/// file-system port, cancel token, chunked copy, free-space probe,
/// in-progress marker and start-up cleanup.
library;

import 'dart:async';

import '../../../library/drift_library_repository.dart'
    show IdGenerator, generateUuidV4;
import '../../../library/import/chunked_copy.dart' show defaultCopyChunkSize;
import '../../../library/import/import_cancel_token.dart';
import '../../../library/import/import_file_system.dart';
import '../../../library/import/zip_import.dart'
    show FreeSpaceProbe, formatStorageSize;
import '../../../library/relative_path.dart';
import '../../../library/storage_root.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import '../model/bounded_parallel.dart';
import 'ingest_prepare.dart';
import 'limits.dart';
import 'sniff.dart' show TextRefusal;
import 'space_estimate.dart';
import 'text_converter.dart' show TextConversionNotes;

/// Where texts and their staging live under the storage root.
abstract final class TextIngestLayout {
  /// One directory per text: `Texts/<text id>/original.<ext>` and
  /// `chapters/` (design D1, D7).
  static const textsDirectory = 'Texts';

  /// One directory per running ingest. On the same volume as [textsDirectory]
  /// so committing renames files instead of copying them again.
  static const stagingDirectory = '.golpo-text-staging';

  /// Marker inside a text directory whose commit has not finished (created
  /// before the first file moves in, removed after the row commit).
  static const inProgressMarker = '.golpo-text-in-progress';

  /// The directory of text [textId], relative to the storage root.
  static RelativePath textDirectory(String textId) =>
      RelativePath.parse('$textsDirectory/$textId');
}

/// A text that was committed: its files are under [directory].
final class IngestedText {
  const IngestedText({
    required this.textId,
    required this.format,
    required this.displayName,
    required this.title,
    required this.authors,
    required this.language,
    required this.sizeBytes,
    required this.sha256,
    required this.convertedVersion,
    required this.chapterCount,
    required this.cacheBytes,
    this.notes = TextConversionNotes.none,
  });

  /// New UUID; the row's id and the directory name.
  final String textId;

  /// The detected format.
  final TextFormat format;

  /// The source's name.
  final String displayName;

  /// The book's title, or [displayName] without its extension.
  final String title;

  /// Authors from the book; empty when unknown.
  final String authors;

  /// Language from the book, if any.
  final String? language;

  /// Size of the stored original.
  final int sizeBytes;

  /// SHA-256 of the stored original, lower-case hex.
  final String sha256;

  /// The converter version that built the cache.
  final int convertedVersion;

  /// Readable chapters in the cache.
  final int chapterCount;

  /// Bytes of the converted cache: chapters, manifest and images (storage
  /// accounting).
  final int cacheBytes;

  /// What the conversion left out or repaired (failed chapters, dropped
  /// images, broken links); empty for a clean book.
  final TextConversionNotes notes;

  /// `Texts/<text id>`.
  RelativePath get directory => TextIngestLayout.textDirectory(textId);

  /// `Texts/<text id>/original.<ext>`.
  RelativePath get original =>
      directory.join(TextStagingLayout.originalName(format));

  /// `Texts/<text id>/chapters`.
  RelativePath get cacheDirectory => directory.join(TextStagingLayout.chapters);
}

/// Called once the files are in `Texts/<text id>/`, to write the rows in one
/// transaction (and, for a replace, swap the link: task 1.8). Throwing
/// removes the text's directory and fails the ingest, so files never exist
/// without a row.
typedef TextIngestCommit = FutureOr<void> Function(IngestedText text);

/// What an ingest ended with.
sealed class TextIngestOutcome {
  const TextIngestOutcome();
}

/// The text is committed.
final class TextIngestSucceeded extends TextIngestOutcome {
  const TextIngestSucceeded(this.text);

  final IngestedText text;

  @override
  String toString() => 'TextIngestSucceeded(${text.textId})';
}

/// The file was refused for [reason] at [stage]; nothing is stored.
final class TextIngestRefused extends TextIngestOutcome {
  const TextIngestRefused(this.stage, this.reason, [this.detail = '']);

  final TextIngestStage stage;
  final TextRefusal reason;

  /// Detail for logs, never shown.
  final String detail;

  /// The user-facing message.
  String get message => reason.message;

  /// The localisation key of [message].
  String get messageKey => reason.messageKey;

  @override
  String toString() =>
      'TextIngestRefused(${stage.name}, ${reason.name}: $detail)';
}

/// Not enough free space for the file plus its converted cache (spec
/// scenario "Not enough space"); nothing is stored.
final class TextIngestNoSpace extends TextIngestOutcome {
  const TextIngestNoSpace({
    required this.stage,
    required this.requiredBytes,
    this.freeBytes,
  });

  /// Where it was found: [TextIngestStage.checkingSpace] before anything
  /// was written, or the stage whose write hit a full device.
  final TextIngestStage stage;

  /// What the ingest needs: the file plus the cache estimate.
  final int requiredBytes;

  /// What the device had free, when known.
  final int? freeBytes;

  /// How much more space is needed, when [freeBytes] is known.
  int? get missingBytes {
    final free = freeBytes;
    return free == null ? null : requiredBytes - free;
  }

  /// "1.1 MB more space is needed" (the amount the spec asks for), or the
  /// whole requirement when the free space is unknown.
  String get message {
    final missing = missingBytes;
    return missing != null && missing > 0
        ? '${formatStorageSize(missing)} more space is needed'
        : '${formatStorageSize(requiredBytes)} of free space is needed';
  }

  @override
  String toString() =>
      'TextIngestNoSpace(${stage.name}, need $requiredBytes, free $freeBytes)';
}

/// Cancelled at [stage]; nothing is stored.
final class TextIngestCancelled extends TextIngestOutcome {
  const TextIngestCancelled(this.stage);

  final TextIngestStage stage;

  @override
  String toString() => 'TextIngestCancelled(${stage.name})';
}

/// A storage, worker or commit failure at [stage]; nothing is stored.
final class TextIngestFailed extends TextIngestOutcome {
  const TextIngestFailed(this.stage, this.detail);

  final TextIngestStage stage;

  /// Detail for logs.
  final String detail;

  @override
  String toString() => 'TextIngestFailed(${stage.name}: $detail)';
}

/// What [TextIngestPipeline.rebuildCache] ended with.
sealed class TextRebuildOutcome {
  const TextRebuildOutcome();
}

/// The cache was rebuilt from the stored original and replaced the old one.
final class TextRebuilt extends TextRebuildOutcome {
  const TextRebuilt({
    required this.convertedVersion,
    required this.chapterCount,
    required this.cacheBytes,
    required this.notes,
  });

  final int convertedVersion;
  final int chapterCount;

  /// Bytes of the new cache: chapters, manifest and images.
  final int cacheBytes;

  final TextConversionNotes notes;

  @override
  String toString() =>
      'TextRebuilt($chapterCount chapters, v$convertedVersion)';
}

/// The stored original is gone, so nothing can be rebuilt (a restored backup
/// holds the row but not the file).
final class TextRebuildFileMissing extends TextRebuildOutcome {
  const TextRebuildFileMissing();

  @override
  String toString() => 'TextRebuildFileMissing()';
}

/// The stored original is refused now (for example it is damaged); the old
/// cache is untouched.
final class TextRebuildRefused extends TextRebuildOutcome {
  const TextRebuildRefused(this.reason, [this.detail = '']);

  final TextRefusal reason;
  final String detail;

  @override
  String toString() => 'TextRebuildRefused(${reason.name}: $detail)';
}

/// Not enough free space to rebuild.
final class TextRebuildNoSpace extends TextRebuildOutcome {
  const TextRebuildNoSpace({required this.requiredBytes, this.freeBytes});

  final int requiredBytes;
  final int? freeBytes;

  @override
  String toString() => 'TextRebuildNoSpace(need $requiredBytes)';
}

/// Cancelled; the old cache is untouched.
final class TextRebuildCancelled extends TextRebuildOutcome {
  const TextRebuildCancelled();

  @override
  String toString() => 'TextRebuildCancelled()';
}

/// A storage or worker failure; the old cache is untouched unless the
/// failure hit the final swap.
final class TextRebuildFailed extends TextRebuildOutcome {
  const TextRebuildFailed(this.detail);

  final String detail;

  @override
  String toString() => 'TextRebuildFailed($detail)';
}

/// One event of a running ingest.
sealed class TextIngestEvent {
  const TextIngestEvent();
}

/// Progress for the card (design D2: "Progress is a stream for the card").
final class TextIngestProgressed extends TextIngestEvent {
  const TextIngestProgressed(this.progress);

  final TextIngestProgress progress;
}

/// The last event.
final class TextIngestFinished extends TextIngestEvent {
  const TextIngestFinished(this.outcome);

  final TextIngestOutcome outcome;
}

/// A running ingest.
final class TextIngestTask {
  TextIngestTask._(this.events, this.outcome);

  /// Progress, ending with one [TextIngestFinished]. A broadcast stream:
  /// listen right after [TextIngestPipeline.start] returns to see every
  /// event.
  final Stream<TextIngestEvent> events;

  /// Completes with the outcome (the same one [TextIngestFinished] carries).
  final Future<TextIngestOutcome> outcome;
}

/// What [TextIngestPipeline.cleanUpStale] removed.
final class TextStaleReport {
  const TextStaleReport({
    required this.removedStaging,
    required this.removedTextDirectories,
    required this.completedTexts,
  });

  /// Staging directories of ingests that never finished.
  final List<String> removedStaging;

  /// `Texts/<id>` directories whose commit never reached the database.
  final List<String> removedTextDirectories;

  /// Texts whose rows were committed but whose marker was left; the marker
  /// was removed and the files kept.
  final List<String> completedTexts;
}

/// Ingests companion text files: checks, worker stages, commit.
///
/// Guarantees:
/// - Nothing is written before the size (100 MB) and free-space checks pass.
/// - The worker writes only in its own directory below the storage root's
///   [TextIngestLayout.stagingDirectory]; that directory is deleted when the ingest ends, whatever the
///   outcome, so staging is left empty.
/// - Nothing is committed unless every stage passed: the files move into
///   `Texts/<text id>/` (marked in progress) and then [TextIngestCommit]
///   runs; if a move or the commit callback fails, the text directory is
///   deleted. A crash in between leaves the marker, and [cleanUpStale]
///   repairs it on the next start.
/// - Cancel is honoured until the commit begins (between stages, at every
///   copy chunk, inside the converter, and after conversion); from then on
///   the ingest completes or rolls back on its own failure.
class TextIngestPipeline {
  TextIngestPipeline({
    required ImportFileSystem fileSystem,
    required StorageRoot storageRoot,
    required this._worker,
    this.freeSpaceBytes,
    this.spaceEstimate = CompanionTextLimits.ingestSpaceEstimateBytes,
    this.parseTimeout = CompanionTextLimits.parseTimeout,
    this.chunkSize = defaultCopyChunkSize,
    IdGenerator? idGenerator,
  }) : _fs = fileSystem,
       _resolver = StorageResolver(storageRoot),
       _newId = idGenerator ?? generateUuidV4;

  final ImportFileSystem _fs;
  final StorageResolver _resolver;
  final TextIngestWorker _worker;
  final IdGenerator _newId;

  /// Free bytes on the storage volume. Without it (or when it answers null
  /// or throws) the ingest proceeds and a full disk fails a write, which
  /// cleans up and reports [TextIngestNoSpace].
  final FreeSpaceProbe? freeSpaceBytes;

  /// The bytes an ingest of a file of the given size needs free.
  final int Function(int fileBytes) spaceEstimate;

  /// Wall-clock budget of validation plus conversion.
  final Duration parseTimeout;

  /// Copy chunk size in bytes.
  final int chunkSize;

  final Set<String> _active = {};

  String get _stagingRoot =>
      _resolver.resolve(RelativePath.parse(TextIngestLayout.stagingDirectory));

  /// Starts ingesting [source]. Cancel with [cancelToken]. [onCommit]
  /// writes the rows once the files are in place (see [TextIngestCommit]).
  TextIngestTask start(
    TextIngestSource source, {
    ImportCancelToken? cancelToken,
    TextIngestCommit? onCommit,
  }) {
    final events = StreamController<TextIngestEvent>.broadcast();
    final outcome = Completer<TextIngestOutcome>();
    final token = cancelToken ?? ImportCancelToken();
    // Start after the caller had a chance to listen; the outcome completes
    // after every event has been delivered.
    scheduleMicrotask(() async {
      final result = await _run(
        source,
        token,
        onCommit,
        (p) => events.add(TextIngestProgressed(p)),
      );
      events.add(TextIngestFinished(result));
      await events.close();
      outcome.complete(result);
    });
    return TextIngestTask._(events.stream, outcome.future);
  }

  /// Ingests [source] and returns the outcome (progress is not observed).
  Future<TextIngestOutcome> ingest(
    TextIngestSource source, {
    ImportCancelToken? cancelToken,
    TextIngestCommit? onCommit,
  }) => start(source, cancelToken: cancelToken, onCommit: onCommit).outcome;

  Future<TextIngestOutcome> _run(
    TextIngestSource source,
    ImportCancelToken token,
    TextIngestCommit? onCommit,
    void Function(TextIngestProgress) progress,
  ) async {
    var stage = TextIngestStage.checkingSpace;
    String? staging;
    final ingestId = _newId();
    _active.add(ingestId);
    try {
      progress(const TextIngestProgress(TextIngestStage.checkingSpace));
      if (token.isCancelled) return TextIngestCancelled(stage);
      final size = source.sizeBytes;
      if (size > CompanionTextLimits.maxFileBytes) {
        return TextIngestRefused(stage, TextRefusal.tooLarge);
      }
      if (size <= 0) return TextIngestRefused(stage, TextRefusal.empty);
      final required = spaceEstimate(size);
      final check = checkFreeSpace(
        neededBytes: required,
        availableBytes: await _freeSpace(),
      );
      if (check case FreeSpaceShort(:final availableBytes)) {
        return TextIngestNoSpace(
          stage: stage,
          requiredBytes: required,
          freeBytes: availableBytes,
        );
      }
      if (token.isCancelled) return TextIngestCancelled(stage);

      staging = '$_stagingRoot/$ingestId';
      final prepared = await _worker.prepare(
        TextPrepareJob(
          source: source,
          stagingDirectory: staging,
          parseTimeout: parseTimeout,
          chunkSize: chunkSize,
        ),
        cancelToken: token,
        onProgress: (p) {
          stage = p.stage;
          progress(p);
        },
      );
      final TextPrepared ready;
      switch (prepared) {
        case final TextPrepared p:
          ready = p;
        case TextPrepareRefused(:final stage, :final reason, :final detail):
          return TextIngestRefused(stage, reason, detail);
        case TextPrepareCancelled(:final stage):
          return TextIngestCancelled(stage);
        case TextPrepareFailed(:final stage, :final storageFull)
            when storageFull:
          return TextIngestNoSpace(
            stage: stage,
            requiredBytes: required,
            freeBytes: await _freeSpace(),
          );
        case TextPrepareFailed(:final stage, :final detail):
          return TextIngestFailed(stage, detail);
      }
      // Cancelled after conversion, before the commit.
      if (token.isCancelled) return TextIngestCancelled(stage);
      stage = TextIngestStage.committing;
      progress(const TextIngestProgress(TextIngestStage.committing));
      return await _commit(source, ready, staging, required, onCommit);
    } on ImportIoException catch (e) {
      return TextIngestFailed(stage, e.message);
    } on Object catch (e) {
      return TextIngestFailed(stage, '$e');
    } finally {
      final dir = staging;
      if (dir != null) await _quietly(() => _fs.delete(dir));
      _active.remove(ingestId);
    }
  }

  /// The absolute path of `Texts/<textId>/chapters`.
  String cacheDirectoryOf(String textId) => _resolver.resolve(
    TextIngestLayout.textDirectory(textId).join(TextStagingLayout.chapters),
  );

  /// The absolute path of the stored original of [textId].
  String originalPathOf(String textId, TextFormat format) => _resolver.resolve(
    TextIngestLayout.textDirectory(textId)
        .join(TextStagingLayout.originalName(format)),
  );

  /// Rebuilds the chapter cache of [textId] from its stored original, on the
  /// worker (off the calling isolate, with progress, cancellation and the
  /// parse budget). The new cache is built in staging and replaces
  /// `Texts/<textId>/chapters` only when it is complete, so a failure or a
  /// cancel leaves the old cache as it was. Never throws.
  Future<TextRebuildOutcome> rebuildCache(
    String textId,
    TextFormat format, {
    ImportCancelToken? cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) async {
    final token = cancelToken ?? ImportCancelToken();
    final ingestId = _newId();
    _active.add(ingestId);
    final staging = '$_stagingRoot/$ingestId';
    try {
      final original = originalPathOf(textId, format);
      final info = await _fs.stat(original);
      if (info == null || !info.isFile) return const TextRebuildFileMissing();
      if (token.isCancelled) return const TextRebuildCancelled();
      final required = spaceEstimate(info.sizeBytes);
      final check = checkFreeSpace(
        neededBytes: required,
        availableBytes: await _freeSpace(),
      );
      if (check case FreeSpaceShort(:final availableBytes)) {
        return TextRebuildNoSpace(
          requiredBytes: required,
          freeBytes: availableBytes,
        );
      }
      final prepared = await _worker.prepare(
        TextPrepareJob(
          source: TextFileSource(
            path: original,
            sizeBytes: info.sizeBytes,
            displayName: TextStagingLayout.originalName(format),
          ),
          stagingDirectory: staging,
          parseTimeout: parseTimeout,
          chunkSize: chunkSize,
        ),
        cancelToken: token,
        onProgress: onProgress,
      );
      switch (prepared) {
        case TextPrepared():
          break;
        case TextPrepareRefused(:final reason, :final detail):
          return TextRebuildRefused(reason, detail);
        case TextPrepareCancelled():
          return const TextRebuildCancelled();
        case TextPrepareFailed(:final storageFull) when storageFull:
          return TextRebuildNoSpace(
            requiredBytes: required,
            freeBytes: await _freeSpace(),
          );
        case TextPrepareFailed(:final detail):
          return TextRebuildFailed(detail);
      }
      if (token.isCancelled) return const TextRebuildCancelled();
      final built =
          '$staging/${TextStagingLayout.text}/'
          '${TextStagingLayout.chapters}';
      final target = cacheDirectoryOf(textId);
      final bytes = await _treeBytes(built);
      // Files are renamed one by one (same volume); a crash in between leaves
      // a cache whose chapter or manifest is missing, which reads as a
      // rebuild.
      await _fs.delete(target);
      await _fs.createDirectory(target, recursive: true);
      await _moveTree(built, target);
      final conversion = prepared.conversion;
      return TextRebuilt(
        convertedVersion: conversion.convertedVersion,
        chapterCount: conversion.chapterCount,
        cacheBytes: bytes,
        notes: conversion.notes,
      );
    } on ImportIoException catch (e) {
      return e.kind == ImportIoErrorKind.storageFull
          ? TextRebuildNoSpace(
              requiredBytes: spaceEstimate(0),
              freeBytes: await _freeSpace(),
            )
          : TextRebuildFailed(e.message);
    } on Object catch (e) {
      return TextRebuildFailed('$e');
    } finally {
      await _quietly(() => _fs.delete(staging));
      _active.remove(ingestId);
    }
  }

  Future<TextIngestOutcome> _commit(
    TextIngestSource source,
    TextPrepared prepared,
    String staging,
    int required,
    TextIngestCommit? onCommit,
  ) async {
    const stage = TextIngestStage.committing;
    final textId = _newId();
    _active.add(textId);
    final target = _resolver.resolve(TextIngestLayout.textDirectory(textId));
    if (await _fs.stat(target) != null) {
      return TextIngestFailed(stage, 'text directory $textId already exists');
    }
    var created = false;
    try {
      await _fs.createDirectory(target, recursive: true);
      created = true;
      final marker = '$target/${TextIngestLayout.inProgressMarker}';
      await (await _fs.createWrite(marker)).close();
      final staged = '$staging/${TextStagingLayout.text}';
      await _moveTree(staged, target);
      final cacheBytes = await _treeBytes(
        '$target/${TextStagingLayout.chapters}',
      );
      final conversion = prepared.conversion;
      final text = IngestedText(
        textId: textId,
        format: prepared.format,
        displayName: source.displayName,
        title: _nonEmpty(conversion.title) ?? _stem(source.displayName),
        authors: conversion.authors,
        language: conversion.language,
        sizeBytes: prepared.sizeBytes,
        sha256: prepared.sha256,
        convertedVersion: conversion.convertedVersion,
        chapterCount: conversion.chapterCount,
        cacheBytes: cacheBytes,
        notes: conversion.notes,
      );
      await onCommit?.call(text);
      created = false;
      // The rows are committed; a marker left by a failure here is removed
      // by the next start-up cleanup.
      await _quietly(() => _fs.delete(marker));
      return TextIngestSucceeded(text);
    } on ImportIoException catch (e) {
      if (e.kind == ImportIoErrorKind.storageFull) {
        return TextIngestNoSpace(
          stage: stage,
          requiredBytes: required,
          freeBytes: await _freeSpace(),
        );
      }
      return TextIngestFailed(stage, e.message);
    } on Object catch (e) {
      return TextIngestFailed(stage, 'commit failed: $e');
    } finally {
      if (created) await _quietly(() => _fs.delete(target));
      _active.remove(textId);
    }
  }

  /// Moves every file below [from] to the same place below [to] (rename on
  /// the same volume), creating the directories.
  Future<void> _moveTree(String from, String to) async {
    // A few renames in flight at once: thousands of chapter files are
    // latency-bound (TXT-329). Each rename is still atomic; a failure waits
    // for the running ones and rethrows.
    await forEachBounded(await _fs.list(from), _parallelFileOps, (name) async {
      final src = '$from/$name';
      final dst = '$to/$name';
      final info = await _fs.stat(src);
      if (info == null) return;
      if (info.isFile) {
        await _fs.rename(src, dst);
      } else {
        await _fs.createDirectory(dst, recursive: true);
        await _moveTree(src, dst);
      }
    });
  }

  static const _parallelFileOps = 8;

  Future<int> _treeBytes(String dir) async {
    var total = 0;
    await forEachBounded(await _fs.list(dir), _parallelFileOps, (name) async {
      final info = await _fs.stat('$dir/$name');
      if (info == null) return;
      // Read `total` only after the await: other lanes add meanwhile.
      final bytes = info.isFile
          ? info.sizeBytes
          : await _treeBytes('$dir/$name');
      total += bytes;
    });
    return total;
  }

  Future<int?> _freeSpace() async {
    try {
      return await freeSpaceBytes?.call();
    } on Object {
      return null;
    }
  }

  /// Removes what crashed ingests left. Call once on start, before any
  /// ingest runs (ingests running in this pipeline are skipped).
  ///
  /// Every staging directory goes. A text directory still holding the
  /// in-progress marker is deleted when [isCommitted] says no row has its
  /// id; otherwise only the marker goes.
  Future<TextStaleReport> cleanUpStale({
    required FutureOr<bool> Function(String textId) isCommitted,
  }) async {
    final removedStaging = <String>[];
    final removedTexts = <String>[];
    final completed = <String>[];
    for (final name in await _fs.list(_stagingRoot)) {
      if (_active.contains(name)) continue;
      await _fs.delete('$_stagingRoot/$name');
      removedStaging.add('${TextIngestLayout.stagingDirectory}/$name');
    }
    final texts = _resolver.resolve(
      RelativePath.parse(TextIngestLayout.textsDirectory),
    );
    for (final name in await _fs.list(texts)) {
      if (_active.contains(name)) continue;
      final rel = RelativePath.tryParse(
        '${TextIngestLayout.textsDirectory}/$name',
      );
      if (rel == null) continue;
      final dir = _resolver.resolve(rel);
      if ((await _fs.stat(dir))?.isFile ?? true) continue;
      if (!(await _fs.list(dir)).contains(TextIngestLayout.inProgressMarker)) {
        continue;
      }
      if (await isCommitted(name)) {
        await _fs.delete('$dir/${TextIngestLayout.inProgressMarker}');
        completed.add(name);
      } else {
        await _fs.delete(dir);
        removedTexts.add(rel.value);
      }
    }
    return TextStaleReport(
      removedStaging: removedStaging,
      removedTextDirectories: removedTexts,
      completedTexts: completed,
    );
  }

  /// The direct child folders of `Texts/` that no running ingest owns and
  /// that [isReferenced] says no `companion_texts` row refers to, by name
  /// (the text id). Loose files and symbolic links (to a folder, to a file or
  /// anywhere outside `Texts/`) are never listed; a missing `Texts/` lists
  /// nothing. Used by the start-up sweep (add-companion-texts 1.27).
  Future<List<String>> unreferencedTextDirectories({
    required FutureOr<bool> Function(String textId) isReferenced,
  }) async {
    final texts = _resolver.resolve(
      RelativePath.parse(TextIngestLayout.textsDirectory),
    );
    if (await _fs.stat(texts) == null) return const [];
    final root = await _fs.resolveLinks(_resolver.root.path);
    final realTexts = await _fs.resolveLinks(texts);
    if (!realTexts.startsWith('$root/')) return const [];
    final orphans = <String>[];
    for (final name in await _fs.list(texts)) {
      if (_active.contains(name)) continue;
      final rel = RelativePath.tryParse(
        '${TextIngestLayout.textsDirectory}/$name',
      );
      if (rel == null) continue;
      final dir = _resolver.resolve(rel);
      try {
        final info = await _fs.stat(dir);
        if (info == null || info.isFile) continue;
        if (await _fs.resolveLinks(dir) != '$realTexts/$name') continue;
        if (await isReferenced(name)) continue;
      } on Object {
        continue;
      }
      orphans.add(name);
    }
    return orphans;
  }

  /// Deletes `Texts/<textId>` (a direct child, as listed by
  /// [unreferencedTextDirectories]). Throws when it cannot be removed.
  Future<void> removeTextDirectory(String textId) async {
    final rel = RelativePath.tryParse(
      '${TextIngestLayout.textsDirectory}/$textId',
    );
    if (rel == null) {
      throw ArgumentError.value(textId, 'textId', 'not a safe folder name');
    }
    await _fs.delete(_resolver.resolve(rel));
  }
}

String? _nonEmpty(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object {
    // Best effort; the start-up cleanup removes what is left.
  }
}
