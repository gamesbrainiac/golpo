/// Watches the watched folder: a scan at launch, polling in the foreground,
/// and a size-stability check before anything is imported (add-library task
/// 2.14, spec "Import from the watched documents folder").
///
/// Pure Dart. The folder, the importer, the clock and the timer are injected,
/// so tests never wait.
library;

import 'dart:async';

import '../import/import_models.dart';
import '../import/import_rejection.dart';
import '../import/import_summary.dart';
import '../metadata_reader.dart';
import 'watched_folder.dart';

/// Imports [requests] one book each (normally `ImportBatch.run` with a
/// resolver that skips duplicates, so a known content hash is never imported
/// twice).
typedef WatchedImporter = Future<ImportSummary> Function(
  List<ImportRequest> requests,
);

/// Schedules [action] after [delay]; defaults to [Timer].
typedef WatcherTimerFactory = Timer Function(Duration delay, void Function());

/// What the watcher is doing.
enum WatchedFolderStatus {
  /// Not started, or stopped with [FolderWatcher.dispose].
  idle,

  /// No folder is chosen: nothing is scanned and nothing is reported.
  noFolder,

  /// Scanning at launch and polling while the app is in the foreground (or
  /// paused in the background, ready to scan on return).
  watching,

  /// The folder is gone or access was revoked. Polling is off; it is tried
  /// again when [FolderWatcher.accessMayHaveReturned] is called or the app
  /// returns to the foreground.
  unavailable,
}

final class _Seen {
  _Seen(this.sizeBytes, this.modifiedAtMs, this.since);

  final int sizeBytes;
  final int? modifiedAtMs;

  /// When this size and modified time were first seen.
  final DateTime since;

  /// Imported, skipped as duplicate or rejected for exactly this size and
  /// modified time: not tried again until either changes.
  bool handled = false;
}

/// The watcher. Call [start] once, then [onForeground] and [onBackground]
/// with the app lifecycle.
final class FolderWatcher {
  FolderWatcher({
    required this.importer,
    WatchedFolderSource? folder,
    this.limits = const WatchedFolderLimits(),
    DateTime Function()? now,
    WatcherTimerFactory? timers,
  }) : _source = folder,
       _now = now ?? DateTime.now,
       _timers = timers ?? Timer.new;

  final WatchedImporter importer;
  final WatchedFolderLimits limits;
  final DateTime Function() _now;
  final WatcherTimerFactory _timers;

  WatchedFolderSource? _source;
  final Map<String, _Seen> _seen = {};
  Timer? _timer;
  Future<void>? _scanning;
  bool _foreground = false;
  bool _started = false;
  bool _disposed = false;
  WatchedFolderStatus _status = WatchedFolderStatus.idle;

  final StreamController<ImportSummary> _summaries =
      StreamController<ImportSummary>.broadcast();
  final StreamController<WatchedFolderStatus> _statuses =
      StreamController<WatchedFolderStatus>.broadcast();

  WatchedFolderStatus get status => _status;

  /// Emits the summary of each scan that imported, rejected or skipped
  /// something. Scans that find nothing to do emit nothing.
  Stream<ImportSummary> get summaries => _summaries.stream;

  /// Emits each change of [status].
  Stream<WatchedFolderStatus> get statuses => _statuses.stream;

  /// Scans once now (the launch scan) and, with the app in the foreground,
  /// keeps polling.
  Future<void> start({bool foreground = true}) async {
    if (_disposed || _started) return;
    _started = true;
    _foreground = foreground;
    _setStatus(
      _source == null
          ? WatchedFolderStatus.noFolder
          : WatchedFolderStatus.watching,
    );
    if (_source == null) return;
    await _scanAndSchedule();
  }

  /// The app came to the foreground: scan now and poll again.
  Future<void> onForeground() async {
    if (_disposed || !_started) return;
    _foreground = true;
    if (_source == null) return;
    await _scanAndSchedule();
  }

  /// The app went to the background: stop polling.
  void onBackground() {
    _foreground = false;
    _timer?.cancel();
    _timer = null;
  }

  /// Uses [source] from now on (null: no folder chosen). Forgets what was
  /// seen. Also the way to resume after access was granted again.
  Future<void> setSource(WatchedFolderSource? source) async {
    if (_disposed) return;
    _source = source;
    _seen.clear();
    _timer?.cancel();
    _timer = null;
    if (!_started) return;
    if (source == null) {
      _setStatus(WatchedFolderStatus.noFolder);
      return;
    }
    _setStatus(WatchedFolderStatus.watching);
    if (_foreground) await _scanAndSchedule();
  }

  /// Tries the folder again after [WatchedFolderStatus.unavailable].
  Future<void> accessMayHaveReturned() async {
    if (_disposed || !_started || _source == null) return;
    if (_status == WatchedFolderStatus.unavailable) {
      _setStatus(WatchedFolderStatus.watching);
    }
    await _scanAndSchedule();
  }

  /// Stops everything. No scan starts afterwards.
  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    await _scanning;
    _setStatus(WatchedFolderStatus.idle);
    await _summaries.close();
    await _statuses.close();
  }

  /// Completes when no scan is running (for tests that drive a manual clock).
  Future<void> whenIdle() async {
    await _scanning;
    // Let the follow-up that schedules the next poll run.
    await Future<void>.delayed(Duration.zero);
  }

  /// One scan, never two at once: a call during a scan waits for it.
  Future<void> scanNow() => _scanning ??= _scan().whenComplete(() {
    _scanning = null;
  });

  Future<void> _scanAndSchedule() async {
    _timer?.cancel();
    _timer = null;
    await scanNow();
    if (_disposed ||
        !_foreground ||
        _source == null ||
        _status != WatchedFolderStatus.watching) {
      return;
    }
    _timer?.cancel();
    _timer = _timers(limits.pollInterval, () {
      _timer = null;
      unawaited(_scanAndSchedule());
    });
  }

  void _setStatus(WatchedFolderStatus status) {
    if (_status == status) return;
    _status = status;
    if (!_statuses.isClosed) _statuses.add(status);
  }

  Future<void> _scan() async {
    final source = _source;
    if (source == null || _disposed) return;
    final List<WatchedFile> listed;
    try {
      listed = await source.list();
    } on WatchedFolderException catch (e) {
      if (e.kind == WatchedFolderErrorKind.other) return; // try next poll
      _seen.clear();
      _setStatus(WatchedFolderStatus.unavailable);
      return;
    } on Object {
      return; // a failed listing is tried again at the next poll
    }
    if (identical(source, _source)) {
      _setStatus(WatchedFolderStatus.watching);
    }

    final now = _now();
    final present = <String>{};
    final candidates = <(WatchedFile, _Seen)>[];
    for (final file in listed) {
      // Only supported audio; this also leaves out partial-download names
      // and hidden files.
      if (file.name.startsWith('.') ||
          AudioFormat.fromExtension(file.name) == null) {
        continue;
      }
      present.add(file.location);
      var seen = _seen[file.location];
      if (seen == null ||
          seen.sizeBytes != file.sizeBytes ||
          seen.modifiedAtMs != file.modifiedAtMs) {
        _seen[file.location] = seen = _Seen(
          file.sizeBytes,
          file.modifiedAtMs,
          now,
        );
        continue; // first sight of this size and time: wait for stability
      }
      if (seen.handled) continue;
      if (now.difference(seen.since) >= limits.stabilityWindow) {
        candidates.add((file, seen));
      }
    }
    // Files that vanished are forgotten, so a new file of the same name is
    // looked at afresh.
    _seen.removeWhere((location, _) => !present.contains(location));
    if (candidates.isEmpty || _disposed) return;

    final requests = [
      for (final (file, _) in candidates) source.requestFor(file),
    ];
    final ImportSummary summary;
    try {
      summary = await importer(requests);
    } on Object {
      // Do not retry a failing file at every poll; a change of its size or
      // time (or a new launch) retries it.
      for (final (_, seen) in candidates) {
        seen.handled = true;
      }
      return;
    }

    final quiet = <int>{};
    for (final r in summary.rejected) {
      if (r.reason == RejectionReason.fileMissing) quiet.add(r.requestIndex);
    }
    for (var i = 0; i < candidates.length; i++) {
      final (file, seen) = candidates[i];
      if (quiet.contains(i)) {
        _seen.remove(file.location); // vanished mid-scan: skipped quietly
        continue;
      }
      // Imported, duplicate or rejected: not retried until it changes.
      seen.handled = true;
    }
    for (final entry in summary.imported) {
      if (entry.requestIndex >= candidates.length) continue;
      final file = candidates[entry.requestIndex].$1;
      try {
        await source.removeSource(file);
      } on Object {
        // Cannot remove: the content hash keeps it from being imported again.
      }
    }
    final visible = ImportSummary(
      imported: summary.imported,
      replaced: summary.replaced,
      rejected: [
        for (final r in summary.rejected)
          if (!quiet.contains(r.requestIndex)) r,
      ],
      skipped: summary.skipped,
      notAttempted: summary.notAttempted,
      cancelled: summary.cancelled,
    );
    final nothing =
        visible.imported.isEmpty &&
        visible.replaced.isEmpty &&
        visible.rejected.isEmpty &&
        visible.skipped.isEmpty &&
        visible.notAttempted.isEmpty;
    if (!nothing && !_summaries.isClosed) _summaries.add(visible);
  }
}
