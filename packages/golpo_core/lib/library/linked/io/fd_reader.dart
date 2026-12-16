/// Positional reads from an open file descriptor through libc `pread`.
///
/// Linked books (design L3 of `add-library`) are read in place: the platform
/// opens the document and hands Dart a descriptor, and Dart reads it with
/// `pread(fd, buf, n, offset)` through `dart:ffi`. `pread` never moves the
/// descriptor's shared file offset, so any isolate of the process can read
/// the same descriptor at the same time and nothing is reopened.
///
/// This library uses `dart:ffi`, so it is exported only from
/// `package:golpo_core/library_import_io.dart`; the pure core barrel does not
/// pull it in.
///
/// Descriptor ownership: an [FdReader] closes its descriptor only when it was
/// created with `ownsFd: true`. On Android the platform's handle table owns
/// the descriptor (it keeps the `ParcelFileDescriptor`) and releases it with
/// `DocumentAccess.close(handle)`, so readers there are created with
/// `ownsFd: false` and closing them only frees their buffer. Views over a
/// reader ([FdChunkReader], [FdByteSource] and the `DescriptorFile` adapter)
/// never close the reader or its descriptor.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../chapters/byte_source.dart';
import '../../import/import_file_system.dart';

/// Why a descriptor read failed.
enum FdReadErrorKind {
  /// The descriptor is not open, or not open for reading (`EBADF`).
  badDescriptor,

  /// The [FdReader] was closed before the read.
  closed,

  /// The file ended before the bytes the caller needed.
  endOfFile,

  /// Any other I/O error reported by the system.
  io,

  /// This platform has no libc `pread` the reader can bind to.
  unsupportedPlatform,
}

/// Thrown by [FdReader] and its views when a read cannot be done.
final class FdReadException implements Exception {
  const FdReadException(this.kind, this.message, {this.errno});

  /// Machine-readable reason.
  final FdReadErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  /// The system error number, when the system reported one.
  final int? errno;

  @override
  String toString() =>
      'FdReadException(${kind.name}${errno == null ? '' : ', errno $errno'})'
      ': $message';
}

/// The system calls an [FdReader] makes. [LibcFdSyscalls] is the real one;
/// tests wrap it to inject interrupted calls and short reads.
abstract interface class FdSyscalls {
  /// `pread(fd, buffer, count, offset)`: bytes read, 0 at end of file, or -1
  /// with the error in [errno].
  int pread(int fd, Pointer<Uint8> buffer, int count, int offset);

  /// The calling thread's `errno` after the last failed call.
  int get errno;

  /// `close(fd)`: 0, or -1 with the error in [errno].
  int close(int fd);

  /// Native memory of [size] bytes, or `nullptr`.
  Pointer<Uint8> allocate(int size);

  /// Frees memory from [allocate].
  void free(Pointer<Uint8> pointer);

  /// A native function that frees memory from [allocate], for finalizers.
  Pointer<NativeFinalizerFunction> get freeFunction;
}

/// `EINTR`: the call was interrupted by a signal before it read anything.
/// The same value (4) on Linux, Android, macOS and iOS.
const int eintr = 4;

/// `EBADF`: not an open descriptor. The same value (9) on every supported
/// platform.
const int ebadf = 9;

typedef _PreadC = IntPtr Function(Int fd, Pointer<Uint8>, Size, Int64);
typedef _PreadDart = int Function(int fd, Pointer<Uint8>, int, int);
typedef _ErrnoC = Pointer<Int> Function();
typedef _ErrnoDart = Pointer<Int> Function();
typedef _CloseC = Int Function(Int);
typedef _CloseDart = int Function(int);
typedef _MallocC = Pointer<Uint8> Function(Size);
typedef _MallocDart = Pointer<Uint8> Function(int);
typedef _FreeC = Void Function(Pointer<Uint8>);
typedef _FreeDart = void Function(Pointer<Uint8>);

/// libc bound through `dart:ffi`.
///
/// Symbols are looked up on first use, never at import, so code that only
/// imports this library on an unsupported platform does not fail. The 64-bit
/// offset is guaranteed by binding `pread64` on Linux and Android (on 32-bit
/// Android `pread` takes a 32-bit `off_t`) and `pread` on macOS and iOS,
/// whose `off_t` is always 64-bit.
///
/// `errno` is read right after a failed call. `dart:ffi` does not capture
/// `errno` for us, so in principle the VM could overwrite it between the two
/// calls; a wrong value turns into a reported error, never a wrong byte.
final class LibcFdSyscalls implements FdSyscalls {
  LibcFdSyscalls._(DynamicLibrary libc)
    : _pread = libc.lookupFunction<_PreadC, _PreadDart>(
        Platform.isMacOS || Platform.isIOS ? 'pread' : 'pread64',
      ),
      _errno = libc.lookupFunction<_ErrnoC, _ErrnoDart>(
        Platform.isMacOS || Platform.isIOS
            ? '__error'
            : Platform.isAndroid
            ? '__errno'
            : '__errno_location',
        isLeaf: true,
      ),
      _close = libc.lookupFunction<_CloseC, _CloseDart>('close'),
      _malloc = libc.lookupFunction<_MallocC, _MallocDart>(
        'malloc',
        isLeaf: true,
      ),
      _free = libc.lookupFunction<_FreeC, _FreeDart>('free', isLeaf: true),
      freeFunction = libc.lookup<NativeFinalizerFunction>('free');

  /// The process-wide instance. Throws [FdReadException] with
  /// [FdReadErrorKind.unsupportedPlatform] on platforms without libc.
  static LibcFdSyscalls get instance => _instance ??= _load();

  static LibcFdSyscalls? _instance;

  static LibcFdSyscalls _load() {
    if (!(Platform.isLinux ||
        Platform.isAndroid ||
        Platform.isMacOS ||
        Platform.isIOS)) {
      throw FdReadException(
        FdReadErrorKind.unsupportedPlatform,
        'descriptor reads need libc, which ${Platform.operatingSystem} '
        'does not have',
      );
    }
    try {
      return LibcFdSyscalls._(
        Platform.isAndroid
            ? DynamicLibrary.open('libc.so')
            : DynamicLibrary.process(),
      );
    } on ArgumentError catch (e) {
      throw FdReadException(
        FdReadErrorKind.unsupportedPlatform,
        'cannot bind libc: ${e.message}',
      );
    }
  }

  final _PreadDart _pread;
  final _ErrnoDart _errno;
  final _CloseDart _close;
  final _MallocDart _malloc;
  final _FreeDart _free;

  @override
  final Pointer<NativeFinalizerFunction> freeFunction;

  @override
  int pread(int fd, Pointer<Uint8> buffer, int count, int offset) =>
      _pread(fd, buffer, count, offset);

  @override
  int get errno => _errno().value;

  @override
  int close(int fd) => _close(fd);

  @override
  Pointer<Uint8> allocate(int size) => _malloc(size);

  @override
  void free(Pointer<Uint8> pointer) => _free(pointer);
}

/// Reads an open descriptor at explicit offsets.
///
/// [length] is the file size the platform reported when it opened the
/// document (Android's `open(uri)` returns `{handle, fd, size}`); reads stop
/// there even if the file has grown. Not safe for concurrent use from one
/// isolate's async code, but each isolate may build its own [FdReader] over
/// the same descriptor.
final class FdReader implements Finalizable {
  /// A reader for [fd], whose file is [length] bytes long. With [ownsFd]
  /// [close] also closes [fd]; see the library comment for the rule.
  FdReader(
    this.fd, {
    required this.length,
    this.ownsFd = false,
    this.label,
    FdSyscalls? syscalls,
  }) : _sys = syscalls ?? LibcFdSyscalls.instance {
    if (fd < 0) {
      throw FdReadException(
        FdReadErrorKind.badDescriptor,
        'not a descriptor: $fd',
        errno: ebadf,
      );
    }
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'must not be negative');
    }
  }

  /// Bytes read through the native buffer per `pread` call.
  static const int chunkSize = 64 * 1024;

  /// Most `EINTR` retries for one call before giving up. A signal storm this
  /// long means something else is wrong.
  static const int maxInterruptRetries = 64;

  /// The descriptor.
  final int fd;

  /// File size in bytes.
  final int length;

  /// Whether [close] closes [fd].
  final bool ownsFd;

  /// What the descriptor is (display name or URI), for messages and as the
  /// adapter's `path`.
  final String? label;

  final FdSyscalls _sys;
  Pointer<Uint8> _buffer = nullptr;
  bool _closed = false;

  static final Map<Pointer<NativeFinalizerFunction>, NativeFinalizer>
  _finalizers = {};

  /// Whether [close] was called.
  bool get isClosed => _closed;

  String get _name => label ?? 'descriptor $fd';

  /// Reads up to `target.length` bytes at [offset] into [target] and returns
  /// how many were read. Fewer than asked only at the end of the file
  /// ([length]); 0 at or after it. Short reads from the system are retried
  /// until the range is full or the system reports the end of file.
  int readInto(int offset, Uint8List target) {
    _checkOpen();
    if (offset < 0) {
      throw RangeError.value(offset, 'offset', 'must not be negative');
    }
    final wanted = max(0, min(target.length, length - offset));
    var done = 0;
    while (done < wanted) {
      final count = min(chunkSize, wanted - done);
      final got = _pread(offset + done, count);
      if (got == 0) break;
      target.setRange(done, done + got, _scratch.asTypedList(got));
      done += got;
    }
    return done;
  }

  /// The [count] bytes at [offset]. Throws [FdReadException] with
  /// [FdReadErrorKind.endOfFile] when the file has fewer.
  Uint8List readExactly(int offset, int count) {
    final bytes = Uint8List(count);
    final got = readInto(offset, bytes);
    if (got != count) {
      throw FdReadException(
        FdReadErrorKind.endOfFile,
        '$_name ended at ${offset + got} before $count bytes at $offset '
        '(length $length)',
      );
    }
    return bytes;
  }

  /// Frees the native buffer and, when [ownsFd], closes [fd]. Further reads
  /// throw [FdReadErrorKind.closed]. Calling it again does nothing.
  void close() {
    if (_closed) return;
    _closed = true;
    if (_buffer != nullptr) {
      _finalizers[_sys.freeFunction]?.detach(this);
      _sys.free(_buffer);
      _buffer = nullptr;
    }
    if (ownsFd && _sys.close(fd) != 0) {
      final errno = _sys.errno;
      // POSIX leaves the descriptor state unspecified after EINTR from close;
      // on Linux and Android it is closed, so it must not be closed again.
      if (errno != eintr) {
        throw FdReadException(
          errno == ebadf ? FdReadErrorKind.badDescriptor : FdReadErrorKind.io,
          'cannot close $_name',
          errno: errno,
        );
      }
    }
  }

  void _checkOpen() {
    if (_closed) {
      throw FdReadException(
        FdReadErrorKind.closed,
        '$_name was read after its reader was closed',
      );
    }
  }

  Pointer<Uint8> get _scratch {
    if (_buffer == nullptr) {
      final pointer = _sys.allocate(chunkSize);
      if (pointer == nullptr) {
        throw const FdReadException(
          FdReadErrorKind.io,
          'out of native memory for the read buffer',
        );
      }
      _buffer = pointer;
      final finalizer = _finalizers.putIfAbsent(
        _sys.freeFunction,
        () => NativeFinalizer(_sys.freeFunction),
      );
      finalizer.attach(this, pointer.cast(), detach: this);
    }
    return _buffer;
  }

  /// One `pread` of at most [count] bytes into the scratch buffer, retried
  /// on `EINTR`. Returns the bytes read (0 at end of file).
  int _pread(int offset, int count) {
    final buffer = _scratch;
    for (var attempt = 0; ; attempt++) {
      final got = _sys.pread(fd, buffer, count, offset);
      if (got >= 0) {
        if (got > count) {
          throw FdReadException(
            FdReadErrorKind.io,
            'pread on $_name returned $got for $count bytes',
          );
        }
        return got;
      }
      final errno = _sys.errno;
      if (errno == eintr && attempt < maxInterruptRetries) continue;
      throw FdReadException(
        errno == ebadf ? FdReadErrorKind.badDescriptor : FdReadErrorKind.io,
        errno == ebadf
            ? '$_name is not an open readable descriptor'
            : 'cannot read $count bytes at $offset from $_name',
        errno: errno,
      );
    }
  }
}

/// A sequential [ChunkReader] over an [FdReader], for the content hashes
/// (`partialContentHashOf`, `fullContentHashOf`). Keeps its own position;
/// [close] does not close the [FdReader].
final class FdChunkReader implements ChunkReader {
  FdChunkReader(this._reader);

  final FdReader _reader;
  int _position = 0;
  bool _closed = false;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    if (_closed) {
      throw const ImportIoException(
        ImportIoErrorKind.other,
        'The file was read after it was closed.',
      );
    }
    try {
      final got = _reader.readInto(
        _position,
        Uint8List.sublistView(buffer, 0, min(length, buffer.length)),
      );
      _position += got;
      return got;
    } on FdReadException catch (e) {
      throw ImportIoException(ImportIoErrorKind.other, e.toString());
    }
  }

  @override
  Future<void> setPosition(int position) async {
    if (position < 0) {
      throw RangeError.value(position, 'position', 'must not be negative');
    }
    _position = position;
  }

  @override
  Future<void> close() async => _closed = true;
}

/// A [ByteSource] over an [FdReader], for the chapter readers. Ranges are
/// checked like every [ByteSource]; [length] is the reader's length.
final class FdByteSource implements ByteSource {
  FdByteSource(this._reader);

  final FdReader _reader;

  @override
  int get length => _reader.length;

  @override
  Uint8List read(int offset, int count) {
    if (offset < 0 || count < 0 || count > maxRead || offset > length - count) {
      throw MalformedChapterData(
        'read of $count bytes at $offset is outside 0..$length',
      );
    }
    final bytes = Uint8List(count);
    if (_reader.readInto(offset, bytes) != count) {
      throw MalformedChapterData('short read at $offset');
    }
    return bytes;
  }
}
