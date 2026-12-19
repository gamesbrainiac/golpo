/// Raw inflate on `dart:io`'s zlib for the zip importer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../zip_import.dart';

/// A [ZipInflater] over `ZLibDecoder(raw: true)` in chunked mode; use
/// [createIoZipInflater] as the [ZipInflaterFactory].
final class IoZipInflater implements ZipInflater {
  IoZipInflater() {
    _sink = ZLibDecoder(raw: true).startChunkedConversion(_Collector(_out));
  }

  final BytesBuilder _out = BytesBuilder(copy: false);
  late final ByteConversionSink _sink;

  @override
  Uint8List add(Uint8List chunk) {
    _sink.add(chunk);
    return _out.takeBytes();
  }

  @override
  Uint8List finish() {
    _sink.close();
    return _out.takeBytes();
  }
}

/// Creates an [IoZipInflater].
ZipInflater createIoZipInflater() => IoZipInflater();

final class _Collector extends ByteConversionSinkBase {
  _Collector(this._out);
  final BytesBuilder _out;

  @override
  void add(List<int> chunk) => _out.add(Uint8List.fromList(chunk));

  @override
  void close() {}
}
