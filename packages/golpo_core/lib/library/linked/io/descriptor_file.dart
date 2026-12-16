/// A minimal `dart:io` [File] over an [FdReader], for readers that only take
/// a [File] or a [RandomAccessFile]: `audio_metadata_reader` and
/// `stream_duration.dart`.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../metadata_reader.dart';
import '../../tag_metadata_reader.dart';
import 'fd_reader.dart';

/// The [File] and [RandomAccessFile] members the adapter implements: exactly
/// what `audio_metadata_reader` 1.8.1 (`readAllMetadata`, its parsers and
/// its `Buffer`) and `stream_duration.dart` use. `File.path` is only read for
/// messages (by `TagMetadataReader.readFileSync` and the tag package's
/// `MetadataParserException.toString`); it is the reader's label or
/// `fd:<n>`, never a path that could be opened. Every other member
/// throws [UnsupportedError]; `fd_reader_test.dart` pins this list against
/// the members the readers really call on every fixture.
const Set<String> descriptorFileMembers = {
  'File.openSync',
  'File.path',
  'RandomAccessFile.closeSync',
  'RandomAccessFile.lengthSync',
  'RandomAccessFile.positionSync',
  'RandomAccessFile.readIntoSync',
  'RandomAccessFile.readSync',
  'RandomAccessFile.setPositionSync',
};

/// A read-only [File] whose bytes come from an [FdReader].
///
/// Every [openSync] gives an independent [RandomAccessFile] with its own
/// position over the same reader. Closing such a handle, or dropping the
/// adapter, never closes the reader or its descriptor: whoever created the
/// [FdReader] closes it (see the ownership rule in `fd_reader.dart`).
///
/// Read errors surface as [FileSystemException] (with the system error
/// number in [OSError.errorCode] when there is one), which is what callers
/// of `dart:io` files already handle.
final class DescriptorFile implements File {
  /// An adapter over [reader]. [onMember] is told the name of every member
  /// called (as in [descriptorFileMembers]), supported or not; the member
  /// pin test uses it.
  DescriptorFile(this.reader, {this.onMember});

  /// Where the bytes come from.
  final FdReader reader;

  /// Observer of member calls, for tests.
  final void Function(String member)? onMember;

  String get _label => reader.label ?? 'fd:${reader.fd}';

  @override
  String get path {
    onMember?.call('File.path');
    return _label;
  }

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) {
    onMember?.call('File.openSync');
    if (mode != FileMode.read) {
      throw UnsupportedError('DescriptorFile is read-only');
    }
    if (reader.isClosed) {
      throw FileSystemException('the descriptor reader is closed', _label);
    }
    return _DescriptorHandle(this);
  }

  @override
  Never noSuchMethod(Invocation invocation) {
    final name = _memberName(invocation);
    onMember?.call('File.$name');
    throw UnsupportedError('DescriptorFile does not support File.$name');
  }

  @override
  String toString() => 'DescriptorFile($_label)';
}

final class _DescriptorHandle implements RandomAccessFile {
  _DescriptorHandle(this._file);

  final DescriptorFile _file;
  int _position = 0;
  bool _closed = false;

  FdReader get _reader => _file.reader;

  String get _label => _reader.label ?? 'fd:${_reader.fd}';

  @override
  String get path {
    _file.onMember?.call('RandomAccessFile.path');
    return _label;
  }

  void _use(String member) {
    _file.onMember?.call('RandomAccessFile.$member');
    if (_closed) {
      throw FileSystemException('$member on a closed handle', _label);
    }
  }

  @override
  int lengthSync() {
    _use('lengthSync');
    return _reader.length;
  }

  @override
  int positionSync() {
    _use('positionSync');
    return _position;
  }

  @override
  RandomAccessFile setPositionSync(int position) {
    _use('setPositionSync');
    if (position < 0) {
      throw FileSystemException('negative position $position', _label);
    }
    _position = position;
    return this;
  }

  @override
  Uint8List readSync(int count) {
    _use('readSync');
    if (count < 0) throw FileSystemException('negative count $count', _label);
    final bytes = Uint8List(max(0, min(count, _reader.length - _position)));
    final got = _read(bytes);
    return got == bytes.length ? bytes : Uint8List.sublistView(bytes, 0, got);
  }

  @override
  int readIntoSync(List<int> buffer, [int start = 0, int? end]) {
    _use('readIntoSync');
    final stop = RangeError.checkValidRange(start, end, buffer.length);
    if (buffer is Uint8List) {
      return _read(Uint8List.sublistView(buffer, start, stop));
    }
    final bytes = Uint8List(stop - start);
    final got = _read(bytes);
    buffer.setRange(start, start + got, bytes);
    return got;
  }

  @override
  void closeSync() {
    _file.onMember?.call('RandomAccessFile.closeSync');
    // The reader and its descriptor belong to whoever created the reader.
    _closed = true;
  }

  int _read(Uint8List into) {
    try {
      final got = _reader.readInto(_position, into);
      _position += got;
      return got;
    } on FdReadException catch (e) {
      throw FileSystemException(
        e.message,
        _label,
        e.errno == null ? null : OSError(e.kind.name, e.errno!),
      );
    }
  }

  @override
  Never noSuchMethod(Invocation invocation) {
    final name = _memberName(invocation);
    _file.onMember?.call('RandomAccessFile.$name');
    throw UnsupportedError(
      'DescriptorFile does not support RandomAccessFile.$name',
    );
  }
}

String _memberName(Invocation invocation) {
  final symbol = invocation.memberName.toString();
  // `Symbol("name")` (or `Symbol("name=")` for a setter).
  return symbol.substring(8, symbol.length - 2);
}

/// Tags, cover, duration and chapters of the [format] file behind [reader],
/// exactly as [TagMetadataReader] reads them from a path. The format must be
/// given (from the display name) because a descriptor has no extension.
/// Throws [MetadataReadException]; does not close [reader].
AudioMetadata readDescriptorMetadata(FdReader reader, AudioFormat format) =>
    const TagMetadataReader().readFileSync(DescriptorFile(reader), format);
