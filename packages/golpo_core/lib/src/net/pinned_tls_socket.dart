/// A [Socket] view of a [RawSecureSocket] (task 3.3, the secure HTTP
/// client).
///
/// Why it exists: `SecureSocket.secure(socket)` detaches the raw socket
/// from the [Socket] it is given, after which `socket.destroy()` does
/// nothing, so a server that never answers the TLS handshake would hold the
/// connection open for as long as it likes, whatever the client's timeouts
/// or cancellation say. The client therefore performs the handshake with
/// [RawSecureSocket.secure] on a [RawSocket] it keeps (closing that
/// [RawSocket] always ends the connection, handshake or not), and hands
/// `HttpClient` this adapter over the finished [RawSecureSocket], whose
/// [destroy] likewise always closes it.
///
/// Only what `HttpClient` uses is meaningful: the byte stream with
/// back-pressure (read events are enabled only while the stream is
/// listened to and not paused), buffered writes with [flush], [close] (a
/// half-close after the buffer drains), [destroy] and [done]. The private
/// `_detachRaw` of [Socket] is not implemented: it is used only by
/// `HttpClientResponse.detachSocket` and `SecureSocket.secure`, which the
/// client never calls on this socket.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// See the library comment.
final class PinnedTlsSocket extends Stream<Uint8List> implements Socket {
  /// Wraps [raw], whose handshake has completed.
  PinnedTlsSocket(this._raw) {
    _raw
      ..readEventsEnabled = false
      ..writeEventsEnabled = false;
    _events = _raw.listen(
      _onEvent,
      onError: _fail,
      onDone: () => _finish(null),
      cancelOnError: true,
    );
  }

  final RawSecureSocket _raw;
  late final StreamSubscription<RawSocketEvent> _events;
  late final StreamController<Uint8List> _input = StreamController(
    onListen: _resumeReading,
    onPause: _pauseReading,
    onResume: _resumeReading,
    onCancel: _pauseReading,
  );
  final _pending = ListQueue<Uint8List>();
  var _offset = 0;
  final _flushes = <Completer<void>>[];
  final _done = Completer<void>();
  var _closing = false;
  var _closed = false;

  @override
  Encoding encoding = utf8;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _input.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  void _resumeReading() {
    if (!_closed) _raw.readEventsEnabled = true;
  }

  void _pauseReading() {
    if (!_closed) _raw.readEventsEnabled = false;
  }

  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        final data = _raw.read();
        if (data != null && data.isNotEmpty && !_input.isClosed) {
          _input.add(data);
        }
      case RawSocketEvent.write:
        _pump();
      case RawSocketEvent.readClosed:
        if (!_input.isClosed) unawaited(_input.close());
      case RawSocketEvent.closed:
        _finish(null);
    }
  }

  @override
  void add(List<int> data) {
    if (_closing || _closed) throw StateError('socket is closed');
    if (data.isEmpty) return;
    _pending.add(data is Uint8List ? data : Uint8List.fromList(data));
    _pump();
  }

  void _pump() {
    if (_closed) return;
    try {
      while (_pending.isNotEmpty) {
        final head = _pending.first;
        _offset += _raw.write(head, _offset, head.length - _offset);
        if (_offset < head.length) {
          _raw.writeEventsEnabled = true;
          return;
        }
        _pending.removeFirst();
        _offset = 0;
      }
    } on Object catch (e, s) {
      _fail(e, s);
      return;
    }
    for (final f in [..._flushes]) {
      f.complete();
    }
    _flushes.clear();
    if (_closing) {
      try {
        _raw.shutdown(SocketDirection.send);
      } on Object {
        // Already closed.
      }
    }
  }

  @override
  Future<void> flush() {
    if (_pending.isEmpty || _closed) return Future.value();
    final f = Completer<void>();
    _flushes.add(f);
    return f.future;
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      add(chunk);
    }
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _fail(error, stackTrace);

  @override
  Future<void> close() {
    if (!_closing && !_closed) {
      _closing = true;
      _pump();
    }
    return done;
  }

  @override
  Future<void> get done => _done.future;

  @override
  void destroy() => _finish(null);

  void _fail(Object error, StackTrace? stackTrace) {
    if (!_closed && !_input.isClosed && _input.hasListener) {
      _input.addError(error, stackTrace);
    }
    _finish(error);
  }

  void _finish(Object? error) {
    if (_closed) return;
    _closed = true;
    _pending.clear();
    for (final f in _flushes) {
      f.complete();
    }
    _flushes.clear();
    unawaited(_events.cancel());
    unawaited(_raw.close().then((_) {}, onError: (Object _) {}));
    if (!_input.isClosed) unawaited(_input.close());
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void write(Object? object) => add(encoding.encode('$object'));

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  int get port => _raw.port;

  @override
  int get remotePort => _raw.remotePort;

  @override
  InternetAddress get address => _raw.address;

  @override
  InternetAddress get remoteAddress => _raw.remoteAddress;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _raw.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) => _raw.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _raw.setRawOption(option);
}
