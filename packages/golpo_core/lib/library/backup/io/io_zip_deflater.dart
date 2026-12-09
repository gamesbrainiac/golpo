/// Raw deflate on `dart:io`'s zlib for the backup zip writer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../zip_stream_writer.dart';

/// A [ZipDeflater] over `ZLibEncoder(raw: true)`; use [createIoZipDeflater]
/// as the [ZipDeflaterFactory].
final class IoZipDeflater implements ZipDeflater {
  IoZipDeflater() {
    _sink = ZLibEncoder(
      raw: true,
      level: 6,
    ).startChunkedConversion(_Collector(_out));
  }

  final BytesBuilder _out = BytesBuilder(copy: false);
  late final ByteConversionSink _sink;

  @override
  Uint8List add(List<int> chunk) {
    _sink.add(chunk);
    return _take();
  }

  @override
  Uint8List finish() {
    _sink.close();
    return _take();
  }

  Uint8List _take() => _out.takeBytes();
}

/// Creates an [IoZipDeflater].
ZipDeflater createIoZipDeflater() => IoZipDeflater();

final class _Collector extends ByteConversionSinkBase {
  _Collector(this._out);
  final BytesBuilder _out;

  @override
  void add(List<int> chunk) => _out.add(Uint8List.fromList(chunk));

  @override
  void close() {}
}
