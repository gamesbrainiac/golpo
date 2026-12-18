/// An in-memory [DecryptingSource] for tests.
library;

import 'dart:async';
import 'dart:typed_data';

import '../output/cast_media.dart';

/// A decrypted download held in memory, streamed in small chunks the way a
/// block cipher would yield it, recording every read and whether it was
/// closed.
final class FakeDecryptingSource implements DecryptingSource {
  /// Creates a source whose decrypted bytes are [bytes], yielded in chunks of
  /// [chunkSize] bytes.
  FakeDecryptingSource(List<int> bytes, {this.chunkSize = 16})
    : _bytes = Uint8List.fromList(bytes);

  final Uint8List _bytes;

  /// The size of each chunk [read] yields.
  final int chunkSize;

  /// The `(start, end)` pairs passed to [read], in order.
  final List<(int, int)> reads = [];

  /// How many times [close] was called.
  int closeCount = 0;

  /// Whether [close] was called.
  bool get closed => closeCount > 0;

  @override
  int get length => _bytes.length;

  @override
  Stream<List<int>> read(int start, int end) async* {
    if (closed) throw StateError('read after close');
    RangeError.checkValidRange(start, end, _bytes.length);
    reads.add((start, end));
    for (var at = start; at < end; at += chunkSize) {
      final stop = at + chunkSize < end ? at + chunkSize : end;
      yield Uint8List.sublistView(_bytes, at, stop);
    }
  }

  @override
  Future<void> close() async => closeCount++;
}
