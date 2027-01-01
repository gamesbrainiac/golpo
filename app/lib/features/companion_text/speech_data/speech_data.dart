/// Fetches, checks, unpacks, keeps and removes the speech data of one
/// language (task 1.3 of follow-the-audio; design D2).
///
/// On disk, below `<storage root>/SpeechData/`:
/// * `<language>-<version>/` holds the finished files. It comes into being by
///   renaming the working directory once every file in it is right, so a
///   crash, a full disk or a cancel never leaves a half that counts.
/// * `<language>-<version>.part/` is the working directory: `<file>.gz.part`
///   (arriving), `<file>.gz.json` (the server's validators, to go on after a
///   break), `<file>.new` (being unpacked), `<file>` (unpacked and checked)
///   and `agreed`, which says that the listener agreed and the work goes on
///   at the next start.
///
/// Each file is checked twice: size and SHA-256 of what arrived, before it is
/// unpacked, and of what was unpacked, before it gets its name. Bytes that
/// fail either check are deleted and never read by anything else.
///
/// Nothing here logs. The requests carry no cookie, no credentials and no
/// header about the app, the device, the listener or the book.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

/// The speech data of one language. [open] it before anything else.
final class SpeechData {
  /// [storageRoot] is the app's storage directory. [engine] moves the bytes;
  /// its owner closes it after [dispose]. [freeBytes] answers null when the
  /// free space is unknown, which stops nothing.
  SpeechData({
    required this.pack,
    required String storageRoot,
    required this._engine,
    required this._connectivity,
    required this._settings,
    this._freeBytes,
    this._verifier = const IsolateFileVerifier(),
  }) : _root = p.join(storageRoot, speechDataDirectoryName);

  final SpeechDataPack pack;
  final String _root;
  final TransferEngine _engine;
  final NetworkConnectivity _connectivity;
  final DownloadNetworkSettings _settings;
  final Future<int?> Function()? _freeBytes;
  final FileVerifier _verifier;

  final _states = StreamController<SpeechDataState>.broadcast(sync: true);
  final _networkChanges = StreamController<void>.broadcast(sync: true);
  final List<StreamSubscription<void>> _subscriptions = [];
  SpeechDataState _state = const SpeechDataMissing();
  _Job? _job;
  Future<void> _last = Future.value();
  bool _disposed = false;

  /// Whether the question waits for its answer, whatever [state] says: a try
  /// that was already on its way may begin meanwhile.
  bool _questionOpen = false;

  /// Whether the finished files have had their check since the app started.
  bool _checked = false;

  Directory get _ready => Directory(p.join(_root, pack.directoryName));
  Directory get _work => Directory(p.join(_root, '${pack.directoryName}.part'));
  File get _agreed => File(p.join(_work.path, 'agreed'));

  /// Where it stands now.
  SpeechDataState get state => _state;

  /// [state] now and after every change.
  Stream<SpeechDataState> get states => Stream.multi((controller) {
    controller.add(_state);
    if (_disposed) {
      unawaited(controller.close());
      return;
    }
    final sub = _states.stream.listen(
      controller.add,
      onDone: () => unawaited(controller.close()),
    );
    controller.onCancel = sub.cancel;
  });

  /// Reads what is on the disk, deletes what is left over from an older
  /// version or an unfinished try, and goes on with a download that the
  /// listener has agreed to. Never throws.
  Future<void> open() => _inTurn(() async {
    if (_subscriptions.isNotEmpty) return;
    void changed([Object? _]) => _networkChanges.add(null);
    _subscriptions
      ..add(_connectivity.kindChanges.listen(changed))
      ..add(_settings.changes.listen(changed));
    try {
      final ready = _isReady();
      final goOn = !ready && _agreed.existsSync();
      final root = Directory(_root);
      if (root.existsSync()) {
        for (final entry in root.listSync(followLinks: false)) {
          final name = p.basename(entry.path);
          final keep =
              !name.startsWith('${pack.language}-') ||
              (ready && name == pack.directoryName) ||
              (goOn && name == p.basename(_work.path));
          if (!keep) entry.deleteSync(recursive: true);
        }
      }
      if (ready) return _set(_readyState());
      if (goOn) _start();
    } on FileSystemException {
      _set(_isReady() ? _readyState() : const SpeechDataMissing());
    }
  });

  /// The question is shown now. False when there is nothing to ask: it is
  /// being asked already, on its way or there.
  bool ask() {
    if (_state is! SpeechDataMissing && _state is! SpeechDataFailed) {
      return false;
    }
    _questionOpen = true;
    _set(const SpeechDataAsking());
    return true;
  }

  /// The listener said no to the question, or closed it. That also ends an
  /// earlier yes whose download has not worked yet, now and after a restart,
  /// and deletes what has arrived of it.
  Future<void> decline() async {
    if (!_questionOpen) return;
    _questionOpen = false;
    if (_state is SpeechDataAsking) _set(const SpeechDataMissing());
    await cancel();
  }

  /// The listener agreed, or tries again after a failure: starts the
  /// download. It goes on by itself after a break and after a restart.
  Future<void> agree() {
    _questionOpen = false;
    return _inTurn(() async {
      if (_disposed || _job != null || _state is SpeechDataReady) return;
      // There after all: only a check of it had failed.
      if (_isReady()) return _set(_readyState());
      try {
        _work.createSync(recursive: true);
        _agreed.writeAsStringSync('');
      } on FileSystemException catch (e) {
        return _set(SpeechDataFailed(_failureOf(e)));
      }
      _start();
    });
  }

  /// Stops the download and deletes what has arrived. Data that is ready
  /// stays; finished files that could not be checked go as well.
  Future<void> cancel() => _inTurn(() async {
    await _stop();
    if (_disposed || _state is SpeechDataReady) return;
    _setGone(_deleteAll());
  });

  /// Deletes the data. [states] says so first, so that nothing opens it any
  /// more; whoever has it open must let go of it then.
  Future<void> remove() => _inTurn(() async {
    await _stop();
    if (_disposed) return;
    _set(const SpeechDataMissing());
    _setGone(_deleteAll());
  });

  /// The files for the recogniser, after a check of their SHA-256: the only
  /// way to them, to be called before each opening. Null when there is no
  /// speech data, or none that can be used: wrong files are deleted and
  /// [states] says so. The check runs once per start of the app, as [open]
  /// looks at the sizes only; data that was installed since then has had it.
  Future<SpeechDataPaths?> checkedPaths() async {
    SpeechDataPaths? paths;
    await _inTurn(() async {
      if (_disposed || _state is! SpeechDataReady) return;
      if (!_checked) {
        for (final file in pack.files) {
          final outcome = await _checkFinished(file);
          if (outcome == VerifyOutcome.match) continue;
          if (!outcome.isMismatch) {
            return _set(const SpeechDataFailed(SpeechDataFailure.device));
          }
          return _set(
            SpeechDataFailed(
              _deleteAll()
                  ? SpeechDataFailure.damaged
                  : SpeechDataFailure.notDeleted,
            ),
          );
        }
        _checked = true;
      }
      if (!_disposed) paths = SpeechDataPaths(pack, _ready.path);
    });
    return paths;
  }

  /// Stops without deleting anything: an unfinished download goes on at the
  /// next [open].
  Future<void> dispose() async {
    _disposed = true;
    _job?.stop();
    await _last;
    await _job?.done;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    await _networkChanges.close();
    await _states.close();
  }

  /// A check that cannot run at all counts as a file that cannot be read.
  Future<VerifyOutcome> _checkFinished(SpeechDataFile file) async {
    try {
      return await _verifier.check(
        VerifyJob(
          path: p.join(_ready.path, file.name),
          sizeBytes: file.bytes,
          sha256: file.sha256,
        ),
      );
    } on Object {
      return VerifyOutcome.unreadable;
    }
  }

  // ------------------------------------------------------------------ work

  /// Runs [action] after all earlier ones, whether or not they failed.
  Future<void> _inTurn(Future<void> Function() action) {
    final done = _last.then((_) => action());
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  void _set(SpeechDataState state) {
    if (_disposed) return;
    _state = state;
    _states.add(state);
  }

  void _start() {
    _set(SpeechDataLoading(doneBytes: 0, totalBytes: pack.downloadBytes));
    final job = _job = _Job();
    job.done = _run(job);
  }

  Future<void> _stop() async {
    final job = _job;
    if (job == null) return;
    job.stop();
    await job.done;
  }

  Future<void> _run(_Job job) async {
    SpeechDataState? end;
    try {
      await _checkFreeSpace();
      for (final file in pack.files) {
        await _fetch(job, file);
      }
      job.check();
      _delete(_ready);
      _work.renameSync(_ready.path);
      _checked = true;
      end = _readyState();
      _deleteFile(p.join(_ready.path, p.basename(_agreed.path)));
    } on _Stopped {
      // Whoever stopped it says what comes next.
    } on _Failure catch (e) {
      end = SpeechDataFailed(e.reason);
    } on FileSystemException catch (e) {
      end = SpeechDataFailed(_failureOf(e));
    } on Object {
      end = const SpeechDataFailed(SpeechDataFailure.device);
    }
    // What may be over at the next start is tried again then, without a new
    // question; the rest is not.
    if (end case SpeechDataFailed(:final reason) when !reason.mayPass) {
      _deleteFile(_agreed.path);
    }
    _job = null;
    if (end != null) _set(end);
  }

  Future<void> _checkFreeSpace() async {
    final free = await _freeBytes?.call();
    if (free == null) return;
    var needed = 0;
    for (final file in pack.files) {
      if (_lengthOf(_done(file)) == file.bytes) continue;
      needed += file.bytes + file.packedBytes - _lengthOf(_part(file));
    }
    if (!const StoragePolicy().check(needed, free).allowed) {
      throw const _Failure(SpeechDataFailure.storageFull);
    }
  }

  String _done(SpeechDataFile file) => p.join(_work.path, file.name);
  String _part(SpeechDataFile file) => '${_done(file)}.gz.part';
  String _validators(SpeechDataFile file) => '${_done(file)}.gz.json';
  String _new(SpeechDataFile file) => '${_done(file)}.new';

  /// Gets [file] into the working directory, unpacked and checked.
  Future<void> _fetch(_Job job, SpeechDataFile file) async {
    job.check();
    final before = pack.files
        .takeWhile((other) => other != file)
        .fold(0, (sum, other) => sum + other.packedBytes);
    void progress(int bytes, {bool preparing = false}) {
      if (job.stopped) return;
      _set(
        SpeechDataLoading(
          doneBytes: before + bytes,
          totalBytes: pack.downloadBytes,
          preparing: preparing,
        ),
      );
    }

    // Left from an earlier try: checked again, as anything else is.
    if (File(_done(file)).existsSync()) {
      progress(file.packedBytes, preparing: true);
      if (await _matches(job, _done(file), file.bytes, file.sha256)) return;
      _deleteFile(_done(file));
    }
    await _transfer(job, file, progress);
    progress(file.packedBytes, preparing: true);
    if (!await _matches(
      job,
      _part(file),
      file.packedBytes,
      file.packedSha256,
    )) {
      _discard(file);
      throw const _Failure(SpeechDataFailure.changed);
    }
    final unpacked = await unpackSpeechData(
      from: _part(file),
      to: _new(file),
      maxBytes: file.bytes,
    );
    if (!unpacked ||
        !await _matches(job, _new(file), file.bytes, file.sha256)) {
      _discard(file);
      throw const _Failure(SpeechDataFailure.changed);
    }
    File(_new(file)).renameSync(_done(file));
    _discard(file);
  }

  /// Deletes all of [file] but its finished form.
  void _discard(SpeechDataFile file) {
    _deleteFile(_part(file));
    _deleteFile(_validators(file));
    _deleteFile(_new(file));
  }

  Future<bool> _matches(_Job job, String path, int bytes, String sha256) async {
    final outcome = await _verifier.check(
      VerifyJob(path: path, sizeBytes: bytes, sha256: sha256),
      stop: job.stopSignal,
    );
    job.check();
    if (outcome == VerifyOutcome.unreadable) {
      throw const _Failure(SpeechDataFailure.device);
    }
    return outcome == VerifyOutcome.match;
  }

  /// Why the network may not be used now, or null when it may.
  WaitingReason? get _blocked {
    final kind = _connectivity.kind;
    if (kind == NetworkKind.offline) return WaitingReason.network;
    return kind.isMetered && _settings.wifiOnly ? WaitingReason.wifi : null;
  }

  /// Downloads [file] as it is offered, going on where it stopped; waits
  /// while the network may not be used.
  Future<void> _transfer(
    _Job job,
    SpeechDataFile file,
    void Function(int bytes) progress,
  ) async {
    while (true) {
      for (var reason = _blocked; reason != null; reason = _blocked) {
        job.check();
        _set(SpeechDataWaiting(forWifi: reason == WaitingReason.wifi));
        await Future.any([_networkChanges.stream.first, job.stopSignal]);
      }
      job.check();
      progress(_lengthOf(_part(file)));
      final (:end, :restarted) = await _attempt(job, file, progress);
      job.check();
      switch (end) {
        case TransferCompleted():
          return;
        case TransferFailed(:final kind):
          // The connection went away; the system says so a moment later.
          if (kind == TransferFailureKind.network && _blocked != null) continue;
          // What has arrived is kept for the next try, unless it is too much
          // or the server could not go on from it.
          if (kind == TransferFailureKind.tooMuchData ||
              (kind == TransferFailureKind.server && restarted)) {
            _discard(file);
          }
          throw _Failure(switch (kind) {
            TransferFailureKind.network => SpeechDataFailure.network,
            TransferFailureKind.tooMuchData => SpeechDataFailure.changed,
            TransferFailureKind.storageFull => SpeechDataFailure.storageFull,
            TransferFailureKind.unknown => SpeechDataFailure.device,
            // Also a sign-in page or a filter of the network in use.
            TransferFailureKind.unsafeLink => SpeechDataFailure.unsafe,
            TransferFailureKind.server ||
            TransferFailureKind.linkRejected ||
            TransferFailureKind.notFound => SpeechDataFailure.source,
          });
        case _:
          // The network may no longer be used: wait.
          continue;
      }
    }
  }

  /// One run of the engine: how it ended, or null when it was stopped, and
  /// whether it had to begin anew.
  Future<({TransferEvent? end, bool restarted})> _attempt(
    _Job job,
    SpeechDataFile file,
    void Function(int bytes) progress,
  ) async {
    final (:etag, :lastModified) = _readValidators(file);
    final request = TransferRequest(
      entryId: 'speech-data-${pack.language}',
      ordinal: pack.files.indexOf(file),
      url: Uri.parse(file.url),
      partFile: _part(file),
      expectedBytes: file.packedBytes,
      allowlist: DomainAllowlist.parse([Uri.parse(file.url).host]),
      offset: _lengthOf(_part(file)),
      etag: etag,
      lastModified: lastModified,
    );
    final end = Completer<TransferEvent?>();
    void finish(TransferEvent? event) {
      if (!end.isCompleted) end.complete(event);
    }

    var restarted = false;
    String? known;
    final events = _engine.events.where((e) => e.id == request.id).listen((e) {
      switch (e) {
        case TransferProgress(
          :final bytesDone,
          :final etag,
          :final lastModified,
        ):
          final now = jsonEncode({'etag': etag, 'lastModified': lastModified});
          if (now != known) _writeValidators(file, known = now);
          progress(bytesDone);
        case TransferRestarted():
          restarted = true;
          known = null;
          progress(0);
        case TransferCompleted() || TransferFailed():
          finish(e);
      }
    });
    final network = _networkChanges.stream.listen((_) {
      if (_blocked != null) finish(null);
    });
    unawaited(job.stopSignal.then((_) => finish(null)));
    try {
      await _engine.start(request);
      return (end: await end.future, restarted: restarted);
    } finally {
      await _engine.pause(request.id);
      await events.cancel();
      await network.cancel();
    }
  }

  ({String? etag, String? lastModified}) _readValidators(SpeechDataFile file) {
    try {
      if (jsonDecode(File(_validators(file)).readAsStringSync()) case {
        'etag': final String? etag,
        'lastModified': final String? at,
      }) {
        return (etag: etag, lastModified: at);
      }
    } on FileSystemException {
      // None kept: the file starts from the beginning.
    } on FormatException {
      // The same.
    }
    return (etag: null, lastModified: null);
  }

  void _writeValidators(SpeechDataFile file, String json) {
    try {
      File(_validators(file)).writeAsStringSync(json);
    } on FileSystemException {
      // Then a break costs a new start; the check sum still decides.
    }
  }

  // ------------------------------------------------------------------ disk

  bool _isReady() => pack.files.every(
    (file) => _lengthOf(p.join(_ready.path, file.name)) == file.bytes,
  );

  SpeechDataReady _readyState() => SpeechDataReady(bytes: pack.installedBytes);

  /// The length of a file, 0 when it is not there.
  static int _lengthOf(String path) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  static void _deleteFile(String path) {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Not there, or left for the next start.
    }
  }

  /// Deletes an unfinished download: first the yes, so that nothing goes on
  /// with it whatever happens next. False when something is left.
  bool _deleteWork() {
    _deleteFile(_agreed.path);
    if (_exists(_agreed.path)) return false;
    _delete(_work);
    return !_exists(_work.path);
  }

  /// The same for the finished files as well.
  bool _deleteAll() {
    _checked = false;
    if (!_deleteWork()) return false;
    _delete(_ready);
    return !_exists(_ready.path);
  }

  void _setGone(bool gone) => _set(
    gone
        ? const SpeechDataMissing()
        : const SpeechDataFailed(SpeechDataFailure.notDeleted),
  );

  static bool _exists(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  static void _delete(Directory directory) {
    try {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the next start, which looks at what is there.
    }
  }

  /// `errno` values of a full disk: ENOSPC, and EDQUOT on Linux and Darwin.
  static const _storageFullErrnos = {28, 122, 69};

  static SpeechDataFailure _failureOf(FileSystemException e) =>
      _storageFullErrnos.contains(e.osError?.errorCode)
      ? SpeechDataFailure.storageFull
      : SpeechDataFailure.device;
}

/// One run from the yes to the end.
final class _Job {
  final _stop = Completer<void>();
  late final Future<void> done;

  bool get stopped => _stop.isCompleted;
  Future<void> get stopSignal => _stop.future;

  void stop() {
    if (!stopped) _stop.complete();
  }

  void check() {
    if (stopped) throw const _Stopped();
  }
}

final class _Stopped implements Exception {
  const _Stopped();
}

final class _Failure implements Exception {
  const _Failure(this.reason);

  final SpeechDataFailure reason;
}

/// Unpacks the gzip file [from] into [to], piece by piece in an isolate, and
/// writes it through to the disk. False when it is no gzip file or holds more
/// than [maxBytes]; never more than that is written. Fails with a
/// [FileSystemException] when the disk does.
Future<bool> unpackSpeechData({
  required String from,
  required String to,
  required int maxBytes,
}) => Isolate.run(() {
  final input = File(from).openSync();
  try {
    final output = File(to).openSync(mode: FileMode.write);
    try {
      final unpacker = gzip.decoder.startChunkedConversion(
        _LimitedFileSink(output, maxBytes),
      );
      while (true) {
        final piece = input.readSync(64 * 1024);
        if (piece.isEmpty) break;
        unpacker.add(piece);
      }
      unpacker.close();
      output.flushSync();
      return true;
    } on FormatException {
      return false;
    } on _TooLarge {
      return false;
    } finally {
      output.closeSync();
    }
  } finally {
    input.closeSync();
  }
});

final class _TooLarge implements Exception {
  const _TooLarge();
}

final class _LimitedFileSink implements Sink<List<int>> {
  _LimitedFileSink(this._file, this._left);

  final RandomAccessFile _file;
  int _left;

  @override
  void add(List<int> data) {
    if (data.length > _left) throw const _TooLarge();
    _left -= data.length;
    _file.writeFromSync(data);
  }

  @override
  void close() {}
}
