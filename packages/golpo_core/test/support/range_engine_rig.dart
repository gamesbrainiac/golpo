/// The real [HttpRangeEngine] against the fake range server, with test
/// doubles for its seams: a permissive [TransferConnectionPolicy] (the fake
/// server is plain HTTP on loopback; the production policy is task 3.7), an
/// [InstantClock] that records backoff waits without waiting, and a
/// [RecordingPartFiles] disk that can run out of space. Shared by
/// `test/downloads/range_engine_test.dart` and the downloads steps.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'fake_range_server.dart';

/// One MiB, the unit of the "MB" in the range scenarios.
const mib = 1024 * 1024;

/// Allows every connection (TEST ONLY: plain HTTP, any host) and records
/// each check. [refuseAt] refuses the hop with that index.
final class PermissiveConnectionPolicy implements TransferConnectionPolicy {
  PermissiveConnectionPolicy({this.refuseAt});

  int? refuseAt;

  /// Every check, in order.
  final List<({Uri target, int hop})> checks = [];

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    checks.add((target: target, hop: hop));
    return hop == refuseAt
        ? const ConnectionRefused('refused by the test policy')
        : const ConnectionAllowed();
  }
}

/// A [Clock] whose timers fire on the next event-loop turn, moving [now]
/// by their delay, so backoff is recorded in [delays] but never waited for.
/// With [hold] set, timers wait until [release] (to stop a transfer during
/// its backoff); [scheduled] reports each new timer.
final class InstantClock implements Clock {
  InstantClock([DateTime? start]) : _now = start ?? DateTime.utc(2026, 12);

  DateTime _now;

  /// Delays of every [schedule] call, in order.
  final List<Duration> delays = [];

  /// Keep timers pending until [release].
  bool hold = false;

  final List<(Duration, void Function())> _held = [];
  final _scheduled = StreamController<Duration>.broadcast();

  /// The delay of each timer as it is scheduled.
  Stream<Duration> get scheduled => _scheduled.stream;

  @override
  DateTime now() => _now;

  @override
  Timer schedule(Duration delay, void Function() callback) {
    delays.add(delay);
    _scheduled.add(delay);
    if (hold) {
      final timer = _HeldTimer();
      _held.add((delay, () => timer.isActive ? callback() : null));
      return timer;
    }
    return Timer(Duration.zero, () {
      _now = _now.add(delay);
      callback();
    });
  }

  /// Fires the held timers.
  void release() {
    hold = false;
    for (final (delay, fire) in List.of(_held)) {
      _now = _now.add(delay);
      fire();
    }
    _held.clear();
  }

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) =>
      throw UnsupportedError('InstantClock has no repeating timers');
}

final class _HeldTimer implements Timer {
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;
}

/// The real disk, recording the largest length each part file reached.
/// With [spaceLeft] set, an append that would go past it fails as ENOSPC.
final class RecordingPartFiles implements PartFileSystem {
  final PartFileSystem _io = const IoPartFileSystem();

  /// Largest length seen per path.
  final Map<String, int> maxLength = {};

  /// Bytes that may still be written in all, or null for no limit.
  int? spaceLeft;

  @override
  Future<PartFileHandle> open(String path) async =>
      _RecordingPartFile(this, path, await _io.open(path));

  @override
  Future<void> delete(String path) => _io.delete(path);
}

final class _RecordingPartFile implements PartFileHandle {
  _RecordingPartFile(this._files, this._path, this._inner);

  final RecordingPartFiles _files;
  final String _path;
  final PartFileHandle _inner;

  @override
  Future<int> length() => _inner.length();

  @override
  Future<void> truncate(int length) => _inner.truncate(length);

  @override
  Future<void> append(List<int> bytes) async {
    final left = _files.spaceLeft;
    if (left != null) {
      if (bytes.length > left) {
        throw FileSystemException(
          'write failed',
          _path,
          const OSError('No space left on device', 28),
        );
      }
      _files.spaceLeft = left - bytes.length;
    }
    await _inner.append(bytes);
    final now = await _inner.length();
    if (now > (_files.maxLength[_path] ?? 0)) _files.maxLength[_path] = now;
  }

  @override
  Future<void> close() => _inner.close();
}

/// A fake range server, a temp directory and the real engine on them.
final class RangeEngineRig {
  RangeEngineRig._(
    this.server,
    this.directory, {
    int? progressBytes,
    TransferConnectionPolicy? connectionPolicy,
  }) {
    engine = HttpRangeEngine(
      policy: connectionPolicy ?? policy,
      clock: clock,
      files: files,
      progressBytes: progressBytes ?? 256 * 1024,
    );
    _subscription = engine.events.listen(events.add);
  }

  /// Starts a server (unless [server] is given) and a temp directory, both
  /// removed in tear-down. [connectionPolicy] replaces the permissive
  /// [policy] (which then sees no checks).
  static Future<RangeEngineRig> start({
    FakeRangeServer? server,
    int? progressBytes,
    TransferConnectionPolicy? connectionPolicy,
  }) async {
    final s = server ?? await FakeRangeServer.start();
    final dir = await Directory.systemTemp.createTemp('golpo-range-');
    final rig = RangeEngineRig._(
      s,
      dir,
      progressBytes: progressBytes,
      connectionPolicy: connectionPolicy,
    );
    addTearDown(rig.close);
    return rig;
  }

  final FakeRangeServer server;
  final Directory directory;
  final PermissiveConnectionPolicy policy = PermissiveConnectionPolicy();
  final InstantClock clock = InstantClock();
  final RecordingPartFiles files = RecordingPartFiles();
  late final HttpRangeEngine engine;
  late final StreamSubscription<TransferEvent> _subscription;

  /// Every event the engine emitted, in order.
  final List<TransferEvent> events = [];

  int _requests = 0;

  /// The part file path of [name].
  String partFile(String name) => '${directory.path}/$name.part';

  /// A request for the virtual file [name] of [size] bytes with fault
  /// [params], declared as [expected] bytes (default [size]).
  TransferRequest request(
    String name, {
    required int size,
    int? expected,
    Map<String, Object> params = const {},
    int offset = 0,
    String? etag,
    String? lastModified,
    Map<String, String> headers = const {},
    Uri? url,
    int? maxWhenUnknown,
  }) => TransferRequest(
    entryId: 'entry-${++_requests}',
    ordinal: 0,
    url: url ?? server.file(name, {'size': size, ...params}),
    partFile: partFile(name),
    expectedBytes: expected ?? size,
    allowlist: DomainAllowlist.parse(['example.org']),
    offset: offset,
    headers: headers,
    etag: etag,
    lastModified: lastModified,
    maxBytesWhenUnknown: maxWhenUnknown,
  );

  /// Starts [request] and completes with its final event.
  Future<TransferEvent> run(TransferRequest request) async {
    final done = engine.events.firstWhere(
      (e) =>
          e.id == request.id && (e is TransferCompleted || e is TransferFailed),
    );
    await engine.start(request);
    return done;
  }

  /// The events of [id], in order.
  List<TransferEvent> eventsOf(String id) => [
    for (final e in events)
      if (e.id == id) e,
  ];

  /// Writes the first [length] bytes of the fault-free [name] of [size]
  /// bytes to its part file and returns the validators they came with.
  Future<({String? etag, String? lastModified})> seedPartFile(
    String name, {
    required int size,
    required int length,
  }) async {
    final validators = await server.download(
      server.file(name, {'size': size}),
      partFile(name),
      length,
    );
    // The seeding request is not part of what the test observes.
    await server.reset();
    return validators;
  }

  /// The SHA-256 (hex) of [path].
  static Future<String> sha256OfFile(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();

  Future<void> close() async {
    await engine.close();
    await _subscription.cancel();
    if (directory.existsSync()) await directory.delete(recursive: true);
  }
}
