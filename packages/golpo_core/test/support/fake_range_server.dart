/// Starts `tools/fake-range-server` (task SRD-301) as a plain `node` child
/// process for the Dart range engine tests: port 0 (the server picks a free
/// one and prints it on its ready line), loopback only, killed by [close].
/// Without `node` on the PATH [start] fails at once with a clear message;
/// a server that prints no ready line fails after [readyTimeout].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// A running fake range server.
final class FakeRangeServer {
  FakeRangeServer._(this._process, this.base, this._stderr);

  /// Longest wait for the ready line.
  static const readyTimeout = Duration(seconds: 20);

  final Process _process;
  final StringBuffer _stderr;
  final HttpClient _http = HttpClient();
  bool _closed = false;

  /// `http://127.0.0.1:<port>`.
  final Uri base;

  /// Starts a server and registers [close] as a tear-down of the current
  /// test (or group, when called from `setUpAll`).
  static Future<FakeRangeServer> start() async {
    final script = _script();
    final Process process;
    try {
      process = await Process.start(
        'node',
        [script],
        environment: {'FAKE_RANGE_HOST': '127.0.0.1', 'FAKE_RANGE_PORT': '0'},
      );
    } on ProcessException catch (e) {
      throw StateError(
        'The fake range server needs Node 22 or newer as `node` on the PATH '
        '(${e.message}).',
      );
    }
    final stderr = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    final ready = Completer<Uri>();
    final pattern = RegExp(r'listening on (http://127\.0\.0\.1:\d+)');
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final match = pattern.firstMatch(line);
          if (match != null && !ready.isCompleted) {
            ready.complete(Uri.parse(match.group(1)!));
          }
        });
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(
            StateError('fake range server exited with $code: $stderr'),
          );
        }
      }),
    );
    final Uri base;
    try {
      base = await ready.future.timeout(readyTimeout);
    } on Object {
      process.kill(ProcessSignal.sigkill);
      rethrow;
    }
    final server = FakeRangeServer._(process, base, stderr);
    addTearDown(server.close);
    return server;
  }

  /// The URL of the virtual file [name] with fault [params] (README).
  Uri file(String name, [Map<String, Object> params = const {}]) =>
      base.replace(
        path: '/files/$name',
        queryParameters: params.isEmpty
            ? null
            : {for (final e in params.entries) e.key: '${e.value}'},
      );

  /// The request log, oldest first (`range`, `ifRange`, `authorization`,
  /// `status`, `url`, ...).
  Future<List<Map<String, Object?>>> requests() async {
    final list = await _json('GET', '/_control/requests') as List<Object?>;
    return [for (final r in list) (r! as Map).cast<String, Object?>()];
  }

  /// The file requests only (no control calls are logged anyway).
  Future<List<Map<String, Object?>>> requestsFor(String name) async => [
    for (final r in await requests())
      if ((r['url']! as String).startsWith('/files/$name')) r,
  ];

  /// Changes the validators of [name], as if the file changed.
  Future<void> bump(String name) =>
      _json('POST', '/_control/bump?path=/files/$name');

  /// Clears hit counters, generations and the request log.
  Future<void> reset() => _json('POST', '/_control/reset');

  /// The SHA-256 (hex) of the virtual file of [size] bytes and [seed].
  Future<String> sha256Of(int size, {int seed = 0}) async {
    final body =
        await _json('GET', '/_control/sha256?size=$size&seed=$seed') as Map;
    return body['sha256']! as String;
  }

  /// Fetches bytes `[0, length)` of [url] (no faults on it) into [path]
  /// and returns the server's ETag and Last-Modified for them.
  Future<({String? etag, String? lastModified})> download(
    Uri url,
    String path,
    int length,
  ) async {
    final request = await _http.getUrl(url);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${length - 1}');
    final response = await request.close();
    expect(response.statusCode, HttpStatus.partialContent);
    final sink = File(path).openWrite();
    await response.pipe(sink);
    return (
      etag: response.headers.value(HttpHeaders.etagHeader),
      lastModified: response.headers.value(HttpHeaders.lastModifiedHeader),
    );
  }

  Future<Object?> _json(String method, String pathAndQuery) async {
    final request = await _http.openUrl(method, base.resolve(pathAndQuery));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('$method $pathAndQuery: ${response.statusCode} $text');
    }
    return jsonDecode(text);
  }

  /// Stops the server (idempotent).
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _http.close(force: true);
    _process.kill();
    try {
      await _process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      _process.kill(ProcessSignal.sigkill);
      await _process.exitCode;
    }
  }

  /// What the server printed on stderr (for failure messages).
  String get stderrText => _stderr.toString();

  static String _script() {
    var dir = Directory.current.absolute;
    while (true) {
      final script = File('${dir.path}/tools/fake-range-server/src/main.mjs');
      if (script.existsSync()) return script.path;
      final parent = dir.parent;
      if (parent.path == dir.path) {
        throw StateError(
          'tools/fake-range-server/src/main.mjs not found above '
          '${Directory.current.path}',
        );
      }
      dir = parent;
    }
  }
}
