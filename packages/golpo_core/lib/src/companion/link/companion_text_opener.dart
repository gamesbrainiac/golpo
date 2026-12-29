/// Opening a linked text for reading, and rebuilding its chapter cache when
/// it is missing, corrupt or built by another converter or cache format
/// (add-companion-texts task 2.10; design D7 "Per-chapter cache and
/// rendering", spec "Large-book performance").
///
/// [CompanionTextOpener.open] answers with the manifest and a lazy chapter
/// loader. A cache that is missing, corrupt, or written by an older converter
/// or cache format is rebuilt from the stored original on the ingest worker
/// (off the calling isolate, with progress and cancellation), at most once at
/// a time per text: a second reader joins the rebuild already running. The
/// reading position stays valid because the reader fits it to the new
/// manifest with `ReadingPositionStore.restore` (it clamps). When the stored
/// original is missing too the answer is [CompanionTextFileMissing].
library;

import 'dart:async';

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../../../library/import/import_cancel_token.dart';
import '../../../library/import/import_file_system.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import '../ingest/ingest_pipeline.dart';
import '../ingest/ingest_prepare.dart' show TextIngestProgress;
import '../ingest/text_converter.dart' show TextConversionNotes;
import '../ingest/text_converter_registry.dart';
import '../model/text_cache_store.dart';
import '../model/text_model.dart';
import '../position/correction_points.dart';
import '../position/word_index.dart';
import 'link_types.dart';

/// What opening a text ended with.
sealed class CompanionTextOpenOutcome {
  const CompanionTextOpenOutcome();
}

/// The text can be read.
final class CompanionTextOpened extends CompanionTextOpenOutcome {
  const CompanionTextOpened(this.text);

  final OpenedCompanionText text;
}

/// No text has that id.
final class CompanionTextNotFound extends CompanionTextOpenOutcome {
  const CompanionTextNotFound(this.textId);

  final String textId;
}

/// The cache has to be rebuilt and the stored original is gone (a restored
/// backup holds the row but not the file): the reader shows the file-missing
/// state with [text]'s `MissingFileAction`.
final class CompanionTextFileMissing extends CompanionTextOpenOutcome {
  const CompanionTextFileMissing(this.text);

  final CompanionTextLink text;
}

/// The cache could not be rebuilt; [outcome] says why (refused, no space,
/// cancelled, failed).
final class CompanionTextOpenFailed extends CompanionTextOpenOutcome {
  const CompanionTextOpenFailed(this.text, this.outcome);

  final CompanionTextLink text;
  final TextRebuildOutcome outcome;
}

/// A text whose cache is readable: its manifest and its chapters, loaded one
/// at a time.
final class OpenedCompanionText {
  OpenedCompanionText._(
    this._opener,
    this.text,
    this._manifest, {
    required this.rebuilt,
    required this.notes,
  });

  final CompanionTextOpener _opener;

  /// The text row as it was when opened.
  final CompanionTextLink text;

  TextManifest _manifest;

  /// Whether opening rebuilt the cache.
  final bool rebuilt;

  /// What the rebuild left out or repaired (empty when not [rebuilt]).
  final TextConversionNotes notes;

  /// The word-offset index of this text (task 3.16): read from
  /// `chapters/words.json`, built and written when the file is missing or
  /// not valid for the cache. Null when it cannot be had (the estimate is
  /// then unavailable). Never throws.
  Future<WordIndex?> wordIndex() => _opener._wordIndex(text);

  /// The stored chapters, for a reader in another isolate (the search by
  /// listening). It repairs nothing: see [loadChapter].
  TextCacheStore get cache => _opener._store(text);

  /// The chapter list. Replaced when a chapter file turns out to be damaged
  /// and the cache is rebuilt while reading.
  TextManifest get manifest => _manifest;

  /// The absolute path of the stored image at model path [path]
  /// (`img/<name>`), or null for an unsafe path.
  String? imageFile(String path) => TextImageBlock.isSafePath(path)
      ? '${_opener.cacheDirectory(text)}/$path'
      : null;

  /// Chapter [index], read from its file. A missing or damaged file triggers
  /// a rebuild (joined if one is running) and one more read; null when the
  /// chapter cannot be had even then (the rebuild failed, or the rebuilt
  /// book has no such chapter). Matches the `loadChapter` of
  /// `ReadingPositionStore.restore`.
  Future<TextChapter?> loadChapter(int index) async {
    final store = _opener._store(text);
    final first = await store.readChapter(_manifest, index);
    if (first is TextChapterReady) return first.chapter;
    final outcome = await _opener._rebuild(text);
    if (outcome is! TextRebuilt) return null;
    final reopened = await store.open(
      currentVersion: currentConverterVersion(text.format),
    );
    if (reopened is! TextCacheReady) return null;
    _manifest = reopened.manifest;
    final second = await store.readChapter(_manifest, index);
    return second is TextChapterReady ? second.chapter : null;
  }
}

/// See the library comment. One instance per app: the single-flight rebuild
/// is per instance.
class CompanionTextOpener {
  CompanionTextOpener({
    required LibraryDatabase database,
    required this._pipeline,
    required ImportFileSystem fileSystem,
  }) : _db = database,
       _fs = fileSystem;

  final LibraryDatabase _db;
  final TextIngestPipeline _pipeline;
  final ImportFileSystem _fs;

  final Map<String, _Rebuild> _rebuilds = {};

  /// The absolute cache directory of [text].
  String cacheDirectory(CompanionTextLink text) =>
      _pipeline.cacheDirectoryOf(text.id);

  WordIndexStore _wordStore(CompanionTextLink text) =>
      WordIndexStore(_fs, cacheDirectory(text));

  Future<WordIndex?> _wordIndex(CompanionTextLink text) async {
    final current = currentConverterVersion(text.format);
    final store = _wordStore(text);
    final ready = await store.loadOrBuild(currentVersion: current);
    if (ready != null) return ready;
    // The cache itself may need rebuilding; that rebuild builds the index.
    if (await _store(text).open(currentVersion: current) is TextCacheReady) {
      return null;
    }
    if (await _rebuild(text) is! TextRebuilt) return null;
    return store.load(currentVersion: current);
  }

  /// The word index of [textId] as it is stored, or null when there is none
  /// that is valid. Unlike [OpenedCompanionText.wordIndex] this never builds
  /// or rebuilds anything.
  Future<WordIndex?> storedWordIndex(String textId) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.id.equals(textId))).getSingleOrNull();
    if (row == null) return null;
    final text = _toLink(row);
    return _wordStore(text)
        .load(currentVersion: currentConverterVersion(text.format));
  }

  TextCacheStore _store(CompanionTextLink text) =>
      TextCacheStore(_fs, cacheDirectory(text));

  /// Whether a rebuild of [textId] is running.
  bool isRebuilding(String textId) => _rebuilds.containsKey(textId);

  /// Opens [textId]. [onRebuildProgress] sees the rebuild's progress when
  /// opening has to rebuild (the fraction is the converting stage's; it never
  /// goes back). [cancelToken] is the token of the rebuild when this call
  /// starts it; a call that joins a running rebuild shares its fate.
  Future<CompanionTextOpenOutcome> open(
    String textId, {
    void Function(TextIngestProgress progress)? onRebuildProgress,
    ImportCancelToken? cancelToken,
  }) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.id.equals(textId))).getSingleOrNull();
    if (row == null) return CompanionTextNotFound(textId);
    final text = _toLink(row);
    final current = currentConverterVersion(text.format);
    final cache = await _store(text).open(currentVersion: current);
    if (cache is TextCacheReady) {
      return CompanionTextOpened(
        OpenedCompanionText._(
          this,
          text,
          cache.manifest,
          rebuilt: false,
          notes: TextConversionNotes.none,
        ),
      );
    }
    final outcome = await _rebuild(
      text,
      onProgress: onRebuildProgress,
      cancelToken: cancelToken,
    );
    switch (outcome) {
      case TextRebuilt(:final notes):
        final reopened = await _store(text).open(currentVersion: current);
        if (reopened is! TextCacheReady) {
          return CompanionTextOpenFailed(
            text,
            const TextRebuildFailed('the rebuilt cache does not open'),
          );
        }
        return CompanionTextOpened(
          OpenedCompanionText._(
            this,
            text,
            reopened.manifest,
            rebuilt: true,
            notes: notes,
          ),
        );
      case TextRebuildFileMissing():
        return CompanionTextFileMissing(text);
      default:
        return CompanionTextOpenFailed(text, outcome);
    }
  }

  Future<TextRebuildOutcome> _rebuild(
    CompanionTextLink text, {
    void Function(TextIngestProgress progress)? onProgress,
    ImportCancelToken? cancelToken,
  }) async {
    var run = _rebuilds[text.id];
    if (run == null) {
      run = _Rebuild(cancelToken ?? ImportCancelToken());
      _rebuilds[text.id] = run;
      final started = run;
      unawaited(
        _pipeline
            .rebuildCache(
              text.id,
              text.format,
              cancelToken: started.token,
              onProgress: started.report,
            )
            .then((outcome) async {
              if (outcome is TextRebuilt &&
                  outcome.convertedVersion != text.convertedVersion) {
                await (_db.update(
                  _db.companionTexts,
                )..where((t) => t.id.equals(text.id))).write(
                  CompanionTextsCompanion(
                    convertedVersion: Value(outcome.convertedVersion),
                  ),
                );
                // Word offsets are counts over the converted text: another
                // converter version may shift them, so the points go.
                await _db.dropCorrectionPointsOfText(text.id);
              }
              if (outcome is TextRebuilt) {
                // The cache directory was replaced wholesale, so the old
                // index is gone: build the new one with it.
                await _wordStore(text)
                    .build(currentVersion: outcome.convertedVersion);
              }
              return outcome;
            })
            .then(started.done.complete, onError: started.done.completeError)
            .whenComplete(() {
              _rebuilds.remove(text.id);
            }),
      );
    }
    if (onProgress != null) {
      run.listeners.add(onProgress);
      // One that joins late may hear nothing more: tell it where things are.
      final last = run.last;
      if (last != null) onProgress(last);
    }
    try {
      return await run.done.future;
    } finally {
      if (onProgress != null) run.listeners.remove(onProgress);
    }
  }

  CompanionTextLink _toLink(CompanionTextRow row) => CompanionTextLink(
    id: row.id,
    bookId: row.bookId,
    format: TextFormat.fromWireName(row.format)!,
    title: row.title,
    authors: row.authors,
    language: row.language,
    sourceKind: TextSourceKind.tryParse(row.sourceKind)!,
    pluginId: row.pluginId,
    pluginItemId: row.pluginItemId,
    size: row.size,
    sha256: row.sha256,
    convertedVersion: row.convertedVersion,
    wholeBookEstimate: row.wholeBookEstimate,
    importedAt: row.importedAt,
  );
}

final class _Rebuild {
  _Rebuild(this.token);

  final ImportCancelToken token;
  final done = Completer<TextRebuildOutcome>();
  final listeners = <void Function(TextIngestProgress)>[];

  /// The newest progress; null before the first.
  TextIngestProgress? last;

  void report(TextIngestProgress progress) {
    last = progress;
    for (final listener in List.of(listeners)) {
      listener(progress);
    }
  }
}
