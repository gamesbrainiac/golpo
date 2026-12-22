/// The Dart `HttpClient` transfer engine (add-search-and-downloads task 3.6,
/// design D8 and D9, spec "Resumable range transfers").
///
/// Per transfer it appends to the part file, whose length on disk is the
/// truth about how many bytes there are:
/// * A resume asks for `Range: bytes=<part length>-` with `If-Range` set to
///   the stored strong ETag, else the stored `Last-Modified`. A part file
///   without any usable validator is not resumed: it is truncated and the
///   file starts from zero (a resume nothing can check could splice two
///   versions of a file).
/// * A `200` to a resume (the range was ignored, or `If-Range` no longer
///   matched) truncates the part file, emits [TransferRestarted] and takes
///   the whole body from byte zero. A `206` whose validator differs from the
///   stored one, or whose `Content-Range` does not start at the part length,
///   restarts from zero with a new request; so does a `416` to a resume.
///   At most [DownloadLimits.maxTransferRestarts] restarts per start.
/// * More bytes than `expectedBytes` abort at the first byte too many
///   (`tooMuchData`); bytes past `expectedBytes` are never written, and the
///   part file is deleted.
/// * A dropped or stalled connection, a body that ends early, a 5xx, 408 or
///   429 is retried after [transferRetryDelay] (exponential, 429 and 503
///   honour `Retry-After`), resuming from the bytes on disk. The count starts
///   again whenever an attempt wrote bytes.
/// * 401, 403 and 410 fail as `linkRejected`, 404 and other 4xx as
///   `notFound`, a full disk as `storageFull`.
///
/// Every connection, the first and each redirect hop, is first put to the
/// injected [TransferConnectionPolicy]; redirects are never followed by the
/// client itself. Descriptor headers go only to the origin (scheme, host and
/// port) of the request's own URL, never to a redirect target on another
/// origin. When the policy answers [PinnedConnectionAllowed] (the
/// production [SecureTransferPolicy] always does), the hop runs on a fresh
/// client of that decision, connected only to the vetted addresses and
/// closed when the hop ends (task 3.7); a policy error that is an
/// [IOException] (a failed name lookup) is retried like a dropped
/// connection.
///
/// Progress is reported once a response's headers arrive (with the
/// validators the server sent) and then at most every
/// [DownloadLimits.transferProgressInterval] or
/// [DownloadLimits.transferProgressBytes], always after the bytes are written,
/// so the part file is never shorter than the last reported progress.
library;

import 'dart:async';
import 'dart:io';

import '../../../playback/clock.dart';
import '../download_limits.dart';
import '../transfer_connection_policy.dart';
import '../transfer_engine.dart';
import '../transfer_retry.dart';
import 'secure_transfer_policy.dart';

/// A part file opened for appending.
abstract interface class PartFileHandle {
  /// Its length on disk now.
  Future<int> length();

  /// Cuts it to [length] bytes; the next [append] writes at [length].
  Future<void> truncate(int length);

  /// Writes [bytes] at the end. Throws [FileSystemException] on failure.
  Future<void> append(List<int> bytes);

  Future<void> close();
}

/// Where part files live; the engine's only access to the disk.
abstract interface class PartFileSystem {
  /// Opens [path] for appending, creating it and its directory if missing.
  Future<PartFileHandle> open(String path);

  /// Deletes [path]; a missing file is not an error.
  Future<void> delete(String path);
}

/// [PartFileSystem] on `dart:io` files.
final class IoPartFileSystem implements PartFileSystem {
  const IoPartFileSystem();

  @override
  Future<PartFileHandle> open(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final raf = await file.open(mode: FileMode.append);
    await raf.setPosition(await raf.length());
    return _IoPartFile(raf);
  }

  @override
  Future<void> delete(String path) async {
    try {
      await File(path).delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }
}

final class _IoPartFile implements PartFileHandle {
  _IoPartFile(this._raf);

  final RandomAccessFile _raf;

  @override
  Future<int> length() => _raf.length();

  @override
  Future<void> truncate(int length) async {
    await _raf.truncate(length);
    await _raf.setPosition(length);
  }

  @override
  Future<void> append(List<int> bytes) async {
    await _raf.writeFrom(bytes);
  }

  @override
  Future<void> close() => _raf.close();
}

/// `errno` values meaning the disk (or the app's quota) is full: ENOSPC on
/// Linux, Android and Darwin, EDQUOT on Linux and on Darwin.
const _storageFullErrnos = {28, 122, 69};

/// The Dart range transfer engine. One instance serves any number of
/// concurrent transfers; [close] it when done.
final class HttpRangeEngine implements TransferEngine {
  /// `policy` decides every connection (no default: task 3.7 supplies the
  /// production policy). `clock` times backoff waits and the progress
  /// cadence. `files` is the disk. [client] defaults to a new `HttpClient`
  /// and serves only hops a policy allows without pins (test policies on the
  /// plain-HTTP fake server); pinned hops get their own client. Either way
  /// the engine turns off automatic decompression and sets
  /// [DownloadLimits.transferConnectTimeout]. `progressBytes` overrides
  /// [DownloadLimits.transferProgressBytes] (tests use a smaller step).
  HttpRangeEngine({
    required this._policy,
    this._clock = const SystemClock(),
    this._files = const IoPartFileSystem(),
    HttpClient? client,
    this._progressBytes = DownloadLimits.transferProgressBytes,
  }) : _client = client ?? HttpClient() {
    _client
      ..autoUncompress = false
      ..connectionTimeout = DownloadLimits.transferConnectTimeout;
  }

  final TransferConnectionPolicy _policy;
  final Clock _clock;
  final PartFileSystem _files;
  final int _progressBytes;
  final HttpClient _client;
  final _events = StreamController<TransferEvent>.broadcast(sync: true);
  final Map<String, _Run> _runs = {};
  bool _closed = false;

  @override
  Stream<TransferEvent> get events => _events.stream;

  /// Ids of the transfers running now.
  Set<String> get running => Set.unmodifiable(_runs.keys);

  @override
  Future<void> start(TransferRequest request) async {
    if (_closed) throw StateError('HttpRangeEngine is closed');
    if (_runs.containsKey(request.id)) {
      throw StateError('transfer ${request.id} is already running');
    }
    final run = _Run(request);
    _runs[request.id] = run;
    run.done = _execute(run);
  }

  @override
  Future<void> pause(String id) => _stop(id);

  @override
  Future<void> cancel(String id) async {
    final run = _runs[id];
    if (run == null) return;
    await _stop(id);
    try {
      await _files.delete(run.request.partFile);
    } on FileSystemException {
      // Left for the orphan cleanup (task 3.12).
    }
  }

  /// Stops every transfer (keeping part files), closes the client and the
  /// event stream.
  Future<void> close() async {
    _closed = true;
    await Future.wait([for (final id in List.of(_runs.keys)) _stop(id)]);
    _client.close(force: true);
    await _events.close();
  }

  Future<void> _stop(String id) async {
    final run = _runs[id];
    if (run == null) return;
    run.stop();
    await run.done;
    if (identical(_runs[id], run)) _runs.remove(id);
  }

  void _emit(_Run run, TransferEvent event) {
    if (!run.stopped && !_events.isClosed) _events.add(event);
  }

  Future<void> _execute(_Run run) async {
    final request = run.request;
    TransferEvent? last;
    PartFileHandle? file;
    try {
      file = await _files.open(request.partFile);
      last = await _transfer(run, file);
    } on FileSystemException catch (e) {
      last = TransferFailed(
        request.id,
        _isStorageFull(e)
            ? TransferFailureKind.storageFull
            : TransferFailureKind.unknown,
        detail: _isStorageFull(e)
            ? 'no space left for the part file'
            : 'part file error ${e.osError?.errorCode ?? ''}'.trim(),
      );
    } on Object catch (e) {
      last = TransferFailed(
        request.id,
        TransferFailureKind.unknown,
        detail: e.runtimeType.toString(),
      );
    } finally {
      run.abortHttp();
      try {
        await file?.close();
      } on FileSystemException {
        // Nothing more to do with it.
      }
    }
    if (!run.stopped &&
        last is TransferFailed &&
        last.kind == TransferFailureKind.tooMuchData) {
      try {
        await _files.delete(request.partFile);
      } on FileSystemException {
        // Left for the orphan cleanup (task 3.12).
      }
    }
    // Forgotten before the last event, so a listener may start it again.
    if (identical(_runs[request.id], run)) _runs.remove(request.id);
    if (last != null) _emit(run, last);
  }

  /// Runs attempts until the file is complete, fails or is stopped (null).
  Future<TransferEvent?> _transfer(_Run run, PartFileHandle file) async {
    final request = run.request;
    final state = _State(
      length: await file.length(),
      etag: request.etag,
      lastModified: request.lastModified,
    );
    final unknown = _unknown(request);
    if (state.length > _limit(request) ||
        (state.length > 0 &&
            (unknown || state.length < request.expectedBytes) &&
            state.ifRange == null)) {
      await _truncate(run, file, state);
    }
    if (!unknown && state.length > 0 && state.length == request.expectedBytes) {
      return TransferCompleted(request.id, bytes: state.length);
    }
    var failures = 0;
    while (!run.stopped) {
      final before = state.length;
      final outcome = await _attempt(run, file, state);
      if (run.stopped) return null;
      switch (outcome) {
        case _Stopped():
          return null;
        case _Finished():
          return TransferCompleted(request.id, bytes: state.length);
        case _Fatal(:final kind, :final detail):
          return TransferFailed(request.id, kind, detail: detail);
        case _Restart(:final detail):
          if (++state.restarts > DownloadLimits.maxTransferRestarts) {
            return TransferFailed(
              request.id,
              TransferFailureKind.server,
              detail: 'restarted too often ($detail)',
            );
          }
          await _truncate(run, file, state);
        case _Retry(:final kind, :final detail, :final retryAfter):
          if (state.length > before) failures = 0;
          final delay = transferRetryDelay(++failures, retryAfter: retryAfter);
          if (delay == null) {
            return TransferFailed(request.id, kind, detail: detail);
          }
          await run.wait(_clock, delay);
      }
    }
    return null;
  }

  /// The most bytes [request] may write: its declared size, or the ceiling
  /// of a file whose size is unknown.
  static int _limit(TransferRequest request) =>
      _unknown(request) ? request.maxBytesWhenUnknown! : request.expectedBytes;

  /// Whether the size of [request] is unknown AND the manager allowed that:
  /// with no permission a zero [TransferRequest.expectedBytes] is just a
  /// file that may not carry a byte.
  static bool _unknown(TransferRequest request) =>
      request.expectedBytes == DownloadLimits.unknownFileSize &&
      request.maxBytesWhenUnknown != null;

  Future<void> _truncate(_Run run, PartFileHandle file, _State state) async {
    await file.truncate(0);
    state
      ..length = 0
      ..etag = null
      ..lastModified = null;
    _emit(run, TransferRestarted(run.request.id));
  }

  /// One request (and its redirect hops) and its body.
  Future<_Outcome> _attempt(_Run run, PartFileHandle file, _State state) async {
    final request = run.request;
    // Bytes without a validator cannot be resumed safely (no `If-Range`):
    // start again from zero.
    if (state.length > 0 && state.ifRange == null) {
      await _truncate(run, file, state);
    }
    final resuming = state.length > 0;
    final ifRange = resuming ? state.ifRange : null;
    var url = request.url;
    for (var hop = 0; ; hop++) {
      final ConnectionDecision decision;
      try {
        decision = await _policy.check(request, url, hop: hop);
      } on IOException {
        if (run.stopped) return const _Stopped();
        return const _Retry(TransferFailureKind.network, 'name lookup failed');
      }
      if (run.stopped) return const _Stopped();
      if (decision case ConnectionRefused(:final reason)) {
        return _Fatal(TransferFailureKind.unsafeLink, reason);
      }
      run.closeHopClient();
      var client = _client;
      var target = url;
      if (decision is PinnedConnectionAllowed) {
        client = run.hopClient = decision.newClient();
        target = decision.pinnedUrl(url);
      }
      final HttpClientResponse response;
      try {
        final http = await client.getUrl(target);
        run.http = http;
        if (run.stopped) {
          http.abort();
          return const _Stopped();
        }
        http.followRedirects = false;
        if (decision is PinnedConnectionAllowed) {
          http.persistentConnection = false;
        }
        if (_sameOrigin(url, request.url)) {
          request.headers.forEach(http.headers.set);
        }
        http.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (resuming) {
          http.headers
            ..set(HttpHeaders.rangeHeader, 'bytes=${state.length}-')
            ..set(HttpHeaders.ifRangeHeader, ifRange!);
        }
        response = await http.close();
      } on FileSystemException {
        rethrow;
      } on TlsException {
        if (run.stopped) return const _Stopped();
        return const _Fatal(
          TransferFailureKind.unsafeLink,
          'secure connection failed',
        );
      } on IOException {
        if (run.stopped) return const _Stopped();
        return const _Retry(TransferFailureKind.network, 'connection failed');
      } on FormatException {
        return const _Fatal(TransferFailureKind.unknown, 'request refused');
      }
      if (run.stopped) return const _Stopped();
      final status = response.statusCode;
      if (_redirects.contains(status)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await _discard(response);
        if (location == null) {
          return const _Fatal(
            TransferFailureKind.unknown,
            'redirect without a location',
          );
        }
        if (hop >= DownloadLimits.maxTransferRedirects) {
          return const _Fatal(
            TransferFailureKind.unknown,
            'too many redirects',
          );
        }
        try {
          url = url.resolve(location);
        } on FormatException {
          return const _Fatal(TransferFailureKind.unknown, 'bad redirect');
        }
        continue;
      }
      return _receive(run, file, state, response, resuming: resuming);
    }
  }

  /// Handles a non-redirect answer.
  Future<_Outcome> _receive(
    _Run run,
    PartFileHandle file,
    _State state,
    HttpClientResponse response, {
    required bool resuming,
  }) async {
    final status = response.statusCode;
    final etag = response.headers.value(HttpHeaders.etagHeader);
    final lastModified = response.headers.value(HttpHeaders.lastModifiedHeader);
    switch (status) {
      case HttpStatus.ok:
        if (resuming) {
          // The range was ignored or `If-Range` no longer matched: the whole
          // (possibly new) file follows. Take it from zero.
          if (++state.restarts > DownloadLimits.maxTransferRestarts) {
            await _discard(response);
            return const _Fatal(
              TransferFailureKind.server,
              'restarted too often (range ignored)',
            );
          }
          await _truncate(run, file, state);
        }
        state
          ..etag = etag
          ..lastModified = lastModified;
      case HttpStatus.partialContent:
        if (!resuming) {
          await _discard(response);
          return const _Fatal(
            TransferFailureKind.unknown,
            'partial answer to a full request',
          );
        }
        final changed =
            (state.etag != null && etag != null && etag != state.etag) ||
            (state.lastModified != null &&
                lastModified != null &&
                lastModified != state.lastModified);
        final start = _contentRangeStart(
          response.headers.value(HttpHeaders.contentRangeHeader),
        );
        if (changed || start != state.length) {
          await _discard(response);
          return _Restart(changed ? 'validator changed' : 'range mismatch');
        }
        state
          ..etag = etag ?? state.etag
          ..lastModified = lastModified ?? state.lastModified;
      case HttpStatus.requestedRangeNotSatisfiable:
        await _discard(response);
        return resuming
            ? const _Restart('range not satisfiable')
            : const _Fatal(TransferFailureKind.server, 'HTTP 416');
      case HttpStatus.unauthorized || HttpStatus.forbidden || HttpStatus.gone:
        await _discard(response);
        return _Fatal(TransferFailureKind.linkRejected, 'HTTP $status');
      case HttpStatus.requestTimeout ||
          HttpStatus.tooManyRequests ||
          HttpStatus.serviceUnavailable:
        final retryAfter = status == HttpStatus.requestTimeout
            ? null
            : _retryAfter(response);
        await _discard(response);
        return _Retry(
          TransferFailureKind.server,
          'HTTP $status',
          retryAfter: retryAfter,
        );
      case >= 500 && < 600:
        await _discard(response);
        return _Retry(TransferFailureKind.server, 'HTTP $status');
      case >= 400 && < 500:
        await _discard(response);
        return _Fatal(TransferFailureKind.notFound, 'HTTP $status');
      default:
        await _discard(response);
        return _Fatal(TransferFailureKind.unknown, 'HTTP $status');
    }
    return _body(run, file, state, response);
  }

  /// Appends the body of a 200 or 206 answer.
  Future<_Outcome> _body(
    _Run run,
    PartFileHandle file,
    _State state,
    HttpClientResponse response,
  ) async {
    final request = run.request;
    void report() => _emit(
      run,
      TransferProgress(
        request.id,
        bytesDone: state.length,
        etag: state.etag,
        lastModified: state.lastModified,
      ),
    );
    // An unknown-size file declares its length only in this answer: more
    // than the cap is refused before a byte is written.
    if (_unknown(request) &&
        response.contentLength >= 0 &&
        state.length + response.contentLength > _limit(request)) {
      return _Fatal(
        TransferFailureKind.tooMuchData,
        'declared ${response.contentLength} bytes, over the '
        '${_limit(request)} byte cap',
      );
    }
    final startLength = state.length;
    report();
    var reportedAt = _clock.now();
    var reportedBytes = state.length;
    // An iterator, not `await for`: a stop must end a body that is waiting
    // for its next chunk (aborting the request does nothing once the
    // headers are in), and cancelling it closes the connection.
    final body = StreamIterator(
      response.timeout(DownloadLimits.transferIdleTimeout),
    );
    try {
      while (await Future.any([body.moveNext(), run.stopSignal])) {
        if (run.stopped) return const _Stopped();
        final chunk = body.current;
        if (chunk.length > _limit(request) - state.length) {
          return _Fatal(
            TransferFailureKind.tooMuchData,
            'aborted at byte ${_limit(request) + 1} of a file declared '
            'as ${_limit(request)} bytes at most',
          );
        }
        await file.append(chunk);
        state.length += chunk.length;
        if (run.stopped) return const _Stopped();
        final now = _clock.now();
        if (state.length - reportedBytes >= _progressBytes ||
            now.difference(reportedAt) >=
                DownloadLimits.transferProgressInterval) {
          report();
          reportedAt = now;
          reportedBytes = state.length;
        }
      }
    } on FileSystemException {
      rethrow;
    } on TimeoutException {
      if (run.stopped) return const _Stopped();
      if (state.length != reportedBytes) report();
      if (_complete(request, state)) return const _Finished();
      return const _Retry(TransferFailureKind.network, 'connection stalled');
    } on IOException {
      if (run.stopped) return const _Stopped();
      if (state.length != reportedBytes) report();
      // Every declared byte arrived and the server then cut the connection
      // (it declared a longer body): the file is complete; verification
      // (task 3.8) judges its bytes.
      if (_complete(request, state)) return const _Finished();
      return const _Retry(TransferFailureKind.network, 'connection dropped');
    } finally {
      await body.cancel();
    }
    if (run.stopped) return const _Stopped();
    if (state.length != reportedBytes) report();
    // A file of unknown size ends with the response (a dropped connection
    // is an error above, never a clean end).
    if (_unknown(request)) {
      // A declared length that the bytes of this answer do not match is a
      // broken transfer, never a clean end.
      final declared = response.contentLength;
      if (declared >= 0 && state.length - startLength != declared) {
        return const _Retry(TransferFailureKind.network, 'body ended early');
      }
      return state.length > 0
          ? const _Finished()
          : const _Retry(TransferFailureKind.network, 'empty body');
    }
    if (state.length == request.expectedBytes) return const _Finished();
    // A clean end before the declared size is an interruption, not a file.
    return const _Retry(TransferFailureKind.network, 'body ended early');
  }

  static bool _complete(TransferRequest request, _State state) =>
      !_unknown(request) && state.length == request.expectedBytes;

  Duration? _retryAfter(HttpClientResponse response) {
    final value = response.headers.value(HttpHeaders.retryAfterHeader)?.trim();
    if (value == null || value.isEmpty) return null;
    final seconds = int.tryParse(value);
    if (seconds != null) return seconds < 0 ? null : Duration(seconds: seconds);
    try {
      final wait = HttpDate.parse(value).difference(_clock.now());
      return wait.isNegative ? Duration.zero : wait;
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _discard(HttpClientResponse response) async {
    final subscription = response.listen(null, onError: (Object _) {});
    await subscription.cancel();
  }

  static bool _isStorageFull(FileSystemException e) =>
      _storageFullErrnos.contains(e.osError?.errorCode);

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port;

  static final _contentRange = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$');

  static int? _contentRangeStart(String? value) {
    final match = _contentRange.firstMatch(value?.trim() ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static const _redirects = {
    HttpStatus.movedPermanently,
    HttpStatus.found,
    HttpStatus.seeOther,
    HttpStatus.temporaryRedirect,
    HttpStatus.permanentRedirect,
  };
}

/// One running transfer.
final class _Run {
  _Run(this.request);

  final TransferRequest request;
  late final Future<void> done;
  bool stopped = false;
  final Completer<bool> _stopped = Completer<bool>();
  HttpClientRequest? http;

  /// The client of the current hop when the policy pinned it; closed when
  /// the next hop starts or the transfer ends.
  HttpClient? hopClient;
  Timer? _timer;
  Completer<void>? _waiting;

  /// Completes with false when the transfer is stopped.
  Future<bool> get stopSignal => _stopped.future;

  void stop() {
    stopped = true;
    if (!_stopped.isCompleted) _stopped.complete(false);
    abortHttp();
    _timer?.cancel();
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  void abortHttp() {
    http?.abort();
    http = null;
    closeHopClient();
  }

  void closeHopClient() {
    hopClient?.close(force: true);
    hopClient = null;
  }

  /// Waits [delay] on [clock]; returns early when stopped.
  Future<void> wait(Clock clock, Duration delay) async {
    if (stopped) return;
    final waiting = _waiting = Completer<void>();
    _timer = clock.schedule(delay, () {
      if (!waiting.isCompleted) waiting.complete();
    });
    await waiting.future;
    _timer = null;
    _waiting = null;
  }
}

/// What one transfer knows about its part file and the server's file.
final class _State {
  _State({required this.length, this.etag, this.lastModified});

  int length;
  String? etag;
  String? lastModified;
  int restarts = 0;

  /// The `If-Range` value: the ETag when strong, else `Last-Modified`.
  String? get ifRange {
    final e = etag;
    if (e != null && e.startsWith('"')) return e;
    return lastModified;
  }
}

sealed class _Outcome {
  const _Outcome();
}

final class _Stopped extends _Outcome {
  const _Stopped();
}

final class _Finished extends _Outcome {
  const _Finished();
}

final class _Fatal extends _Outcome {
  const _Fatal(this.kind, this.detail);

  final TransferFailureKind kind;
  final String detail;
}

final class _Restart extends _Outcome {
  const _Restart(this.detail);

  final String detail;
}

final class _Retry extends _Outcome {
  const _Retry(this.kind, this.detail, {this.retryAfter});

  final TransferFailureKind kind;
  final String detail;
  final Duration? retryAfter;
}
