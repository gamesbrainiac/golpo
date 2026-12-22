/// An in-process HTTP range server on loopback for the download wiring tests
/// (task 3.37): the Dart equivalent of `tools/fake-range-server` for what the
/// app tests need. Files are byte arrays; each answers `Range` and `If-Range`
/// with 206, carries an `ETag`, and can refuse with a status a number of
/// times or stop after some bytes and hold the connection open.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// One file the server holds.
final class ServedFile {
  ServedFile(this.bytes, {this.refuseWith, this.refusals = 0, this.holdAfter});

  /// The content.
  final Uint8List bytes;

  /// Status sent instead of the file, [refusals] times.
  int? refuseWith;
  int refusals;

  /// Send this many bytes of a fresh (non-range) request, then hold the
  /// connection until [release]. Null: send everything.
  int? holdAfter;

  final List<Completer<void>> _held = [];

  /// Lets every held response finish.
  void release() {
    holdAfter = null;
    for (final c in _held) {
      if (!c.isCompleted) c.complete();
    }
    _held.clear();
  }

  String get etag => '"${bytes.length}-${bytes.isEmpty ? 0 : bytes.last}"';
}

/// The server. [close] it in a tear-down.
final class RangeFileServer {
  RangeFileServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<RangeFileServer> start() async =>
      RangeFileServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final Map<String, ServedFile> files = {};

  /// The `Range` header of every file request, in order (null: none).
  final List<({String path, String? range, int status})> requests = [];

  /// Bytes sent of a held response, per path, once they are flushed.
  final Map<String, Completer<void>> _holding = {};

  /// `http://127.0.0.1:<port>/<name>`.
  Uri url(String name) => Uri.parse('http://127.0.0.1:${_server.port}/$name');

  /// Completes once a response of [name] is holding after its first bytes.
  Future<void> holding(String name) =>
      (_holding[name] ??= Completer<void>()).future;

  Future<void> _handle(HttpRequest request) async {
    final name = request.uri.path.substring(1);
    final file = files[name];
    final response = request.response..bufferOutput = false;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (file == null) {
      requests.add((path: name, range: range, status: 404));
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final refuse = file.refuseWith;
    if (refuse != null && file.refusals > 0) {
      file.refusals--;
      requests.add((path: name, range: range, status: refuse));
      response.statusCode = refuse;
      await response.close();
      return;
    }
    var start = 0;
    final match = RegExp(r'^bytes=(\d+)-$').firstMatch(range ?? '');
    final ifRange = request.headers.value(HttpHeaders.ifRangeHeader);
    final ranged = match != null && (ifRange == null || ifRange == file.etag);
    if (ranged) start = int.parse(match.group(1)!);
    final total = file.bytes.length;
    response.headers
      ..set(HttpHeaders.etagHeader, file.etag)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..contentLength = total - start;
    if (ranged) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-${total - 1}/$total',
      );
    }
    requests.add((path: name, range: range, status: response.statusCode));
    final hold = file.holdAfter;
    try {
      if (!ranged && hold != null && hold < total) {
        response.add(file.bytes.sublist(0, hold));
        await response.flush();
        final released = Completer<void>();
        file._held.add(released);
        final waiting = _holding[name] ??= Completer<void>();
        if (!waiting.isCompleted) waiting.complete();
        await released.future;
        response.add(file.bytes.sublist(hold));
      } else {
        response.add(file.bytes.sublist(start));
      }
      await response.close();
    } on Object {
      // The client went away (a stopped transfer).
    }
  }

  Future<void> close() async {
    for (final f in files.values) {
      f.release();
    }
    await _server.close(force: true);
  }
}
