/// The book source of a book still downloading (add-search-and-downloads
/// task 3.15; design D14; downloads spec "Play while downloading";
/// add-playback design decision 8).
///
/// [DownloadBookSource] serves an `audiobook` entry that is not finished
/// from its staging directory: every file of the entry in descriptor order,
/// at `DownloadPaths.stagedFileOf`, and as available only the files in state
/// `complete` (verified, decrypted when encrypted, and moved into staging;
/// never a `.part` file or an undecrypted one). Anything else (a book the
/// library holds, an unknown id, folder order) goes to the [library] source
/// it wraps, so the player can use one source for both.
///
/// What is known up front comes from the entry: the file count, title and
/// author; names, durations and chapters come from the optional `playback`
/// object of the entry's `metadataJson` ([downloadPlaybackMetadata]). The
/// descriptor carries no per-file length, so without that object a file's
/// duration is zero (unknown) and the player reports `totalIsPartial` until
/// it has decoded the files. Nothing is probed here.
///
/// [watchAvailableFiles] follows the store's change feed
/// ([ObservedDownloadStore.changes]); there is no polling and no timer:
///
/// * a file that becomes complete (in order or not) emits the new set;
/// * progress on the entry (bytes or a file step) re-emits the unchanged set
///   at most once per [DownloadLimits.playbackProgressInterval], so the
///   player's stall clock runs only when the download really stops;
/// * a paused (or waiting, or queued) entry reports nothing and is not an
///   error: a player waiting on it shows the wait as stalled after
///   `PlaybackLimits.waitingStallTimeout` and offers to keep waiting or
///   stop, and it resumes by itself once the download completes the file;
/// * an entry that needs attention emits a [BookSourceException]
///   (`missingFiles`, [DownloadStop.failed]) and closes: a retry of the
///   download restarts it and a new watch follows it again;
/// * a removed entry (cancel is the only removal) emits a
///   [BookSourceException] (`unknownBook`, [DownloadStop.cancelled]) and
///   closes;
/// * a finished entry closes the stream without an error: its files are in
///   the library now (see `DownloadPlaybackHandover` for the switch).
///
/// Between the library's commit and the manager's confirmation the entry is
/// still active but the library already holds the book: from then on [open]
/// and [watchAvailableFiles] answer from [library], so the player can move
/// to the library copy before the staged files are deleted.
///
/// Listening positions are not touched here: the engine keeps them as it
/// does for any source.
library;

import 'dart:async';
import 'dart:convert';

import '../../library/db/tables.dart'
    show DownloadEntryState, DownloadFileState, DownloadKind;
import '../../library/import/import_file_system.dart';
import '../../playback/book_source.dart';
import '../../playback/clock.dart';
import '../plugins/contracts/contract_limits.dart';
import '../plugins/contracts/contract_text.dart' show readDisplayText;
import '../plugins/contracts/download_descriptor.dart';
import 'download_limits.dart';
import 'download_manager.dart' show DownloadPaths;
import 'download_models.dart';
import 'download_store.dart';

/// The words the player shows about a download it plays from.
abstract final class DownloadPlaybackStrings {
  /// The download was cancelled while its book played.
  static const cancelled = 'Download cancelled';

  /// The download stopped and needs attention while its book played.
  static const failed = 'Download needs attention';

  /// The finished download could not be moved onto its library copy, so the
  /// player paused rather than play files that are being deleted.
  static const switchFailed =
      'Playback paused: the downloaded book moved to the library. '
      'Play it again from the library.';

  /// The text of [stop].
  static String forStop(DownloadStop stop) => switch (stop) {
    DownloadStop.cancelled => cancelled,
    DownloadStop.failed => failed,
  };
}

/// The key of the playback object in an entry's `metadataJson`.
const downloadPlaybackKey = 'playback';

/// The key in an entry's `metadataJson` of the per-file titles (a list of
/// strings, one per file, `''` for none): what the library names each file's
/// chapter at hand-over.
const downloadFileTitlesKey = 'fileTitles';

/// The key in an entry's `metadataJson` of the plugin's cover address (a
/// string), fetched after the hand-off through the host's checked fetcher.
const downloadCoverUrlKey = 'coverUrl';

/// The `playback` object for an entry's `metadataJson`: per file (by
/// ordinal) a display name and a duration, and the chapters on the book's
/// timeline. Entries may be null or missing (unknown).
///
/// ```json
/// {"playback": {"files": [{"name": "01.mp3", "durationMs": 600000}],
///               "chapters": [{"title": "One", "startMs": 0,
///                             "endMs": 600000}]}}
/// ```
Map<String, Object?> downloadPlaybackMetadata({
  List<String?> fileNames = const [],
  List<Duration?> fileDurations = const [],
  List<PlayableChapter> chapters = const [],
}) {
  final count = fileNames.length > fileDurations.length
      ? fileNames.length
      : fileDurations.length;
  return {
    'files': [
      for (var i = 0; i < count; i++)
        {
          if (i < fileNames.length && fileNames[i] != null)
            'name': fileNames[i],
          if (i < fileDurations.length && fileDurations[i] != null)
            'durationMs': fileDurations[i]!.inMilliseconds,
        },
    ],
    'chapters': [
      for (final c in chapters)
        {
          'title': c.title,
          'startMs': c.start.inMilliseconds,
          'endMs': c.end.inMilliseconds,
        },
    ],
  };
}

/// The per-file titles for an entry's `metadataJson` ([downloadFileTitlesKey]):
/// the descriptor's chapter titles when there is one chapter per file, `''`
/// for a title that is not displayable; null otherwise.
List<String>? downloadFileTitlesFromDescriptor(DownloadDescriptor descriptor) {
  if (descriptor.chapters.length != descriptor.files.length) return null;
  return [
    for (final c in descriptor.chapters)
      readDisplayText(
            c.title,
            maxLength: ContractLimits.chapterTitleMaxLength,
          ).text ??
          '',
  ];
}

/// The `playback` object for a book that is being enqueued, from what the
/// plugin's descriptor carries, or null when it carries nothing usable.
///
/// The contract has no per-file title or duration (a file is a URL, a size,
/// a type and a hash), only the optional chapter list `[{title,
/// durationSeconds?}]`. So:
/// * chapters are written when EVERY chapter has a positive duration (they
///   then tile the book's timeline from zero; a list with a gap would be
///   dropped by the reader anyway): at most [ContractLimits.maxChapters],
///   titles re-sanitised to [ContractLimits.chapterTitleMaxLength], each
///   duration at most [ContractLimits.maxDurationSeconds];
/// * a single-file book also gets that file's duration, the chapters' sum;
/// * file names and the durations of several files stay absent (nothing
///   says which chapter ends which file). No audio file is probed.
Map<String, Object?>? downloadPlaybackFromDescriptor(
  DownloadDescriptor descriptor,
) {
  final source = descriptor.chapters;
  if (source.isEmpty || source.length > ContractLimits.maxChapters) return null;
  final chapters = <PlayableChapter>[];
  var at = Duration.zero;
  for (final c in source) {
    final seconds = c.durationSeconds;
    if (seconds == null ||
        seconds <= 0 ||
        seconds > ContractLimits.maxDurationSeconds) {
      return null;
    }
    final title = readDisplayText(
      c.title,
      maxLength: ContractLimits.chapterTitleMaxLength,
    ).text;
    if (title == null) return null;
    final end = at + Duration(seconds: seconds);
    chapters.add(
      PlayableChapter(
        index: chapters.length,
        title: title,
        start: at,
        end: end,
      ),
    );
    at = end;
  }
  return downloadPlaybackMetadata(
    fileDurations: descriptor.files.length == 1 ? [at] : const [],
    chapters: chapters,
  );
}

/// What the `playback` object says; lenient: anything malformed is unknown.
final class _PlaybackMetadata {
  const _PlaybackMetadata(this.names, this.durations, this.chapters);

  static const none = _PlaybackMetadata({}, {}, []);

  final Map<int, String> names;
  final Map<int, Duration> durations;
  final List<PlayableChapter> chapters;

  static _PlaybackMetadata parse(String? json) {
    if (json == null) return none;
    Object? root;
    try {
      root = jsonDecode(json);
    } on FormatException {
      return none;
    }
    if (root is! Map) return none;
    final playback = root[downloadPlaybackKey];
    if (playback is! Map) return none;
    final names = <int, String>{};
    final durations = <int, Duration>{};
    final files = playback['files'];
    if (files is List) {
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        if (f is! Map) continue;
        final name = f['name'];
        if (name is String && name.isNotEmpty) names[i] = name;
        final ms = f['durationMs'];
        if (ms is int && ms > 0) durations[i] = Duration(milliseconds: ms);
      }
    }
    return _PlaybackMetadata(names, durations, _chapters(playback['chapters']));
  }

  /// Chapters in order that tile from zero; none when any is malformed.
  static List<PlayableChapter> _chapters(Object? raw) {
    if (raw is! List) return const [];
    final out = <PlayableChapter>[];
    var at = 0;
    for (final c in raw) {
      if (c is! Map) return const [];
      final title = c['title'];
      final start = c['startMs'];
      final end = c['endMs'];
      if (title is! String || start is! int || end is! int) return const [];
      if (start != at || end <= start) return const [];
      out.add(
        PlayableChapter(
          index: out.length,
          title: title,
          start: Duration(milliseconds: start),
          end: Duration(milliseconds: end),
        ),
      );
      at = end;
    }
    return out;
  }
}

/// A [BookSource] over the download queue's staging directory.
final class DownloadBookSource implements BookSource {
  /// [store] is read for entries and files, [changes] says which entry ids
  /// changed (`ObservedDownloadStore.changes` of the store the manager
  /// writes), [fileSystem] checks that complete files are still staged and
  /// [clock] spaces progress reports. [library] answers for every book this
  /// source does not hold.
  DownloadBookSource({
    required this._store,
    required this._changes,
    required this._paths,
    required ImportFileSystem fileSystem,
    required this._clock,
    this._library,
  }) : _fs = fileSystem;

  final DownloadStore _store;
  final Stream<String> _changes;
  final DownloadPaths _paths;
  final ImportFileSystem _fs;
  final Clock _clock;
  final BookSource? _library;
  final Set<_Watch> _watches = {};
  bool _disposed = false;

  /// Ends every watch (its stream closes without an error) and refuses new
  /// ones (they close at once). Idempotent.
  Future<void> dispose() async {
    _disposed = true;
    final open = List.of(_watches);
    _watches.clear();
    for (final w in open) {
      await w.close();
    }
  }

  /// The unfinished audiobook entry of [bookId], or null.
  Future<DownloadRecord?> _downloading(String bookId) async {
    final record = await _store.findByBook(bookId);
    if (record == null ||
        record.entry.kind != DownloadKind.audiobook ||
        record.entry.state == DownloadEntryState.finished) {
      return null;
    }
    return record;
  }

  /// Whether the library holds [bookId] (it committed the hand-off).
  Future<bool> _libraryHolds(String bookId) async {
    final library = _library;
    if (library == null) return false;
    try {
      await library.open(bookId);
      return true;
    } on BookSourceException catch (e) {
      return e.failure != BookSourceFailure.unknownBook;
    }
  }

  PlayableBook _bookOf(DownloadRecord record) {
    final entry = record.entry;
    final meta = _PlaybackMetadata.parse(entry.metadataJson);
    final files = [...record.files]
      ..sort((a, b) => a.ordinal.compareTo(b.ordinal));
    return PlayableBook(
      id: entry.bookId,
      title: entry.title,
      author: entry.author,
      files: [
        for (final f in files)
          PlayableFile(
            index: f.ordinal,
            // A file of an unknown type never completes (the finisher
            // refuses it), so the ordinal-only path is never read.
            location:
                _paths.stagedFileOf(entry, f) ??
                _paths.legacyStagedFile(entry.id, f.ordinal),
            duration: meta.durations[f.ordinal] ?? Duration.zero,
            name: meta.names[f.ordinal],
          ),
      ],
      chapters: meta.chapters,
    );
  }

  Future<bool> _staged(String path) async {
    try {
      return await _fs.stat(path) != null;
    } on ImportIoException {
      return false;
    }
  }

  @override
  Future<PlayableBook> open(String bookId) async {
    final record = await _downloading(bookId);
    final library = _library;
    if (record == null || await _libraryHolds(bookId)) {
      if (library != null) return library.open(bookId);
      throw BookSourceException(BookSourceFailure.unknownBook, bookId);
    }
    final book = _bookOf(record);
    if (book.files.isEmpty) {
      throw BookSourceException(BookSourceFailure.noFiles, bookId);
    }
    final missing = <int>[];
    for (final f in record.files) {
      if (f.state != DownloadFileState.complete) continue;
      final path = _paths.stagedFileOf(record.entry, f);
      if (path == null || !await _staged(path)) missing.add(f.ordinal);
    }
    if (missing.isNotEmpty) {
      missing.sort();
      throw BookSourceException(
        BookSourceFailure.missingFiles,
        bookId,
        missingIndexes: missing,
        missingNames: [for (final i in missing) book.files[i].displayName],
        fileCount: book.files.length,
      );
    }
    return book;
  }

  @override
  Stream<Set<int>> watchAvailableFiles(String bookId) {
    late final StreamController<Set<int>> out;
    _Watch? watch;
    out = StreamController<Set<int>>(
      onListen: () {
        if (_disposed) {
          unawaited(out.close());
          return;
        }
        final w = watch = _Watch(this, bookId, out);
        _watches.add(w);
        unawaited(w.start());
      },
      onCancel: () async {
        final w = watch;
        if (w == null) return;
        _watches.remove(w);
        await w.stop();
      },
    );
    return out.stream;
  }

  @override
  Future<String?> nextBookId(String bookId) async =>
      // A download sits in no folder until the library holds it; the library
      // answers for the folder it lands in.
      await _library?.nextBookId(bookId);
}

/// One listener of [DownloadBookSource.watchAvailableFiles].
final class _Watch {
  _Watch(this.source, this.bookId, this.out);

  final DownloadBookSource source;
  final String bookId;
  final StreamController<Set<int>> out;

  StreamSubscription<String>? _changes;
  StreamSubscription<Set<int>>? _piped;
  String? _entryId;
  bool _changedEarly = false;
  bool _reading = false;
  bool _dirty = false;
  bool _done = false;

  Set<int>? _last;
  DateTime? _lastReport;
  Map<int, (DownloadFileState, int)> _seen = const {};

  Future<void> start() async {
    // Listen before the first read so no change is missed.
    _changes = source._changes.listen((id) {
      if (_entryId == null) {
        _changedEarly = true;
      } else if (id == _entryId) {
        _refresh();
      }
    });
    DownloadRecord? record;
    var inLibrary = false;
    try {
      record = await source._downloading(bookId);
      if (record != null) inLibrary = await source._libraryHolds(bookId);
    } on Object catch (e) {
      if (!_done) _fail(e);
      return;
    }
    if (_done) return;
    if (record == null || inLibrary) {
      await _changes?.cancel();
      _changes = null;
      if (_done) return;
      final library = source._library;
      if (library == null) {
        out.add(<int>{});
        return;
      }
      _piped = library
          .watchAvailableFiles(bookId)
          .listen(
            out.add,
            onError: out.addError,
            onDone: () => unawaited(close()),
          );
      return;
    }
    _entryId = record.entry.id;
    _apply(record);
    if (_changedEarly) _refresh();
  }

  /// Reads the entry again; changes that arrive meanwhile coalesce into one
  /// more read.
  void _refresh() {
    if (_done) return;
    if (_reading) {
      _dirty = true;
      return;
    }
    _reading = true;
    unawaited(() async {
      try {
        do {
          _dirty = false;
          final record = await source._store.find(_entryId!);
          if (_done) return;
          _apply(record);
        } while (_dirty && !_done);
      } on Object catch (e) {
        if (!_done) _fail(e);
      } finally {
        _reading = false;
      }
    }());
  }

  void _apply(DownloadRecord? record) {
    if (_done) return;
    if (record == null) {
      _fail(
        BookSourceException(
          BookSourceFailure.unknownBook,
          bookId,
          downloadStop: DownloadStop.cancelled,
        ),
      );
      return;
    }
    final files = record.files;
    final complete = {
      for (final f in files)
        if (f.state == DownloadFileState.complete) f.ordinal,
    };
    final seen = {for (final f in files) f.ordinal: (f.state, f.bytesDone)};
    final progressed = _progressed(seen);
    _seen = seen;
    final last = _last;
    final state = record.entry.state;
    final now = source._clock.now();
    if (last == null || !_sameSet(last, complete)) {
      _report(complete, now);
    } else if (state == DownloadEntryState.active &&
        progressed &&
        now.difference(_lastReport!) >=
            DownloadLimits.playbackProgressInterval) {
      _report(complete, now);
    }
    switch (state) {
      case DownloadEntryState.finished:
        unawaited(close());
      case DownloadEntryState.needsAttention:
        final missing = [
          for (final f in files)
            if (f.state != DownloadFileState.complete) f.ordinal,
        ]..sort();
        _fail(
          BookSourceException(
            BookSourceFailure.missingFiles,
            bookId,
            missingIndexes: missing,
            fileCount: files.length,
            downloadStop: DownloadStop.failed,
          ),
        );
      case _:
        break;
    }
  }

  /// Whether a file moved on (a step, or more bytes) since the last read.
  bool _progressed(Map<int, (DownloadFileState, int)> now) {
    if (_seen.isEmpty) return false;
    for (final MapEntry(:key, :value) in now.entries) {
      final before = _seen[key];
      if (before == null) return true;
      if (value.$1 != before.$1 || value.$2 > before.$2) return true;
    }
    return false;
  }

  void _report(Set<int> complete, DateTime now) {
    _last = complete;
    _lastReport = now;
    out.add(Set.of(complete));
  }

  void _fail(Object error) {
    if (_done) return;
    out.addError(error);
    unawaited(close());
  }

  /// Stops listening (the listener cancelled).
  Future<void> stop() async {
    _done = true;
    await _changes?.cancel();
    await _piped?.cancel();
    _changes = null;
    _piped = null;
  }

  /// Stops and closes the stream.
  Future<void> close() async {
    if (_done && out.isClosed) return;
    await stop();
    source._watches.remove(this);
    if (!out.isClosed) unawaited(out.close());
  }

  static bool _sameSet(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);
}
