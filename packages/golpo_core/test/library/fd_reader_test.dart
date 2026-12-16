@TestOn('mac-os || linux')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' as tags;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/chapters/byte_source.dart';
import 'package:golpo_core/library/stream_duration.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

/// Every audio fixture, whatever the manifest says about it.
List<File> _fixtures() =>
    Directory(_audioDir).listSync().whereType<File>().where((f) {
      final name = f.uri.pathSegments.last;
      return AudioFormat.fromExtension(name) != null && name.contains('.');
    }).toList()..sort((a, b) => a.path.compareTo(b.path));

String _name(File f) => f.uri.pathSegments.last;

typedef _OpenC = Int Function(Pointer<Uint8>, Int);
typedef _OpenDart = int Function(Pointer<Uint8>, int);
typedef _CloseC = Int Function(Int);
typedef _CloseDart = int Function(int);

final _libc = DynamicLibrary.process();
final _open = _libc.lookupFunction<_OpenC, _OpenDart>('open');
final _close = _libc.lookupFunction<_CloseC, _CloseDart>('close');

/// A real read-only descriptor for [path] (Dart does not expose fds).
int _openFd(String path) {
  final sys = LibcFdSyscalls.instance;
  final bytes = Uint8List.fromList([...path.codeUnits, 0]);
  final cPath = sys.allocate(bytes.length);
  try {
    cPath.asTypedList(bytes.length).setAll(0, bytes);
    final fd = _open(cPath, 0); // O_RDONLY is 0 on Linux and macOS.
    if (fd < 0) throw StateError('cannot open $path (errno ${sys.errno})');
    return fd;
  } finally {
    sys.free(cPath);
  }
}

/// A reader that owns a fresh descriptor for [file].
FdReader _readerFor(File file) => FdReader(
  _openFd(file.path),
  length: file.lengthSync(),
  ownsFd: true,
  label: _name(file),
);

/// The metadata, or the kind of the error, so failures compare too.
Object _outcome(AudioMetadata Function() read) {
  try {
    return read();
  } on MetadataReadException catch (e) {
    return e.kind;
  }
}

/// Wraps the real syscalls to inject interrupted calls and short reads.
final class _FlakySyscalls implements FdSyscalls {
  _FlakySyscalls({this.interruptions = 0, this.maxChunk = 1 << 30});

  final LibcFdSyscalls _real = LibcFdSyscalls.instance;
  int interruptions;
  final int maxChunk;
  int? _errno;
  int preadCalls = 0;

  @override
  int pread(int fd, Pointer<Uint8> buffer, int count, int offset) {
    preadCalls++;
    if (interruptions > 0) {
      interruptions--;
      _errno = eintr;
      return -1;
    }
    _errno = null;
    return _real.pread(fd, buffer, min(count, maxChunk), offset);
  }

  @override
  int get errno => _errno ?? _real.errno;

  /// Every descriptor passed to [close], in call order.
  final List<int> closed = <int>[];

  @override
  int close(int fd) {
    closed.add(fd);
    return _real.close(fd);
  }

  @override
  Pointer<Uint8> allocate(int size) => _real.allocate(size);

  @override
  void free(Pointer<Uint8> pointer) => _real.free(pointer);

  @override
  Pointer<NativeFinalizerFunction> get freeFunction => _real.freeFunction;
}

void main() {
  const tagReader = TagMetadataReader();
  final temp = Directory.systemTemp.createTempSync('golpo_fd_');
  tearDownAll(() => temp.deleteSync(recursive: true));

  test('there are fixtures of every format', () {
    final formats = {
      for (final f in _fixtures()) AudioFormat.fromExtension(_name(f)),
    };
    expect(formats, containsAll(AudioFormat.values));
  });

  group('every fixture reads the same through a descriptor as by path', () {
    for (final file in _fixtures()) {
      final name = _name(file);
      final format = AudioFormat.fromExtension(name)!;

      test(name, () async {
        final reader = _readerFor(file);
        addTearDown(reader.close);

        // Metadata, cover and chapters (or the same error kind).
        final byPath = _outcome(() => tagReader.readSync(file.path));
        final byFd = _outcome(() => readDescriptorMetadata(reader, format));
        expect(byFd, byPath, reason: 'metadata');
        if (byPath is AudioMetadata) {
          expect(byFd, isA<AudioMetadata>());
          final viaFd = byFd as AudioMetadata;
          expect(viaFd.chapters, byPath.chapters);
          expect(viaFd.cover, byPath.cover);
          expect(viaFd.duration, byPath.duration);
        }

        // The chapter readers through the descriptor ByteSource.
        final duration = byPath is AudioMetadata
            ? byPath.duration
            : const Duration(hours: 1);
        expect(
          readEmbeddedChaptersFrom(FdByteSource(reader), format, duration),
          readEmbeddedChapters(file.path, format, duration),
          reason: 'chapters',
        );

        // Content hashes through the descriptor ChunkReader.
        const fs = IoImportFileSystem();
        final size = file.lengthSync();
        expect(
          await partialContentHashOf(FdChunkReader(reader), size),
          await partialContentHash(fs, file.path, size),
          reason: 'partial hash',
        );
        expect(
          await fullContentHashOf(FdChunkReader(reader), size),
          await fullContentHash(fs, file.path, size),
          reason: 'full hash',
        );
      });
    }
  });

  group('DescriptorFile', () {
    test('the readers use exactly the pinned members', () {
      final used = <String>{};
      for (final file in _fixtures()) {
        final reader = _readerFor(file);
        addTearDown(reader.close);
        final adapter = DescriptorFile(reader, onMember: used.add);
        for (final getImage in [true, false]) {
          try {
            tags.readAllMetadata(adapter, getImage: getImage);
          } on tags.MetadataParserException {
            // Unparseable fixtures still exercise the members.
          }
        }
        for (final measure in [mp3Duration, adtsDuration]) {
          final handle = adapter.openSync();
          try {
            measure(handle);
          } on Object {
            // Not every fixture is a frame stream; the calls still count.
          } finally {
            handle.closeSync();
          }
        }
        _outcome(
          () => readDescriptorMetadata(
            reader,
            AudioFormat.fromExtension(_name(file))!,
          ),
        );
        _outcome(
          () => tagReader.readFileSync(
            adapter,
            AudioFormat.fromExtension(_name(file))!,
          ),
        );
      }
      expect(
        used,
        descriptorFileMembers,
        reason:
            'audio_metadata_reader or stream_duration.dart now uses a '
            'different set of File/RandomAccessFile members; implement them '
            'in DescriptorFile and update descriptorFileMembers',
      );
    });

    test('every other member throws UnsupportedError', () {
      final file = _fixtures().first;
      final reader = _readerFor(file);
      addTearDown(reader.close);
      final adapter = DescriptorFile(reader);
      expect(adapter.existsSync, throwsUnsupportedError);
      expect(adapter.readAsBytesSync, throwsUnsupportedError);
      expect(adapter.lengthSync, throwsUnsupportedError);
      expect(
        () => adapter.openSync(mode: FileMode.write),
        throwsUnsupportedError,
      );
      final handle = adapter.openSync();
      expect(() => handle.writeFromSync([1]), throwsUnsupportedError);
      expect(handle.readByteSync, throwsUnsupportedError);
      expect(() => handle.read(1), throwsUnsupportedError);
      handle.closeSync();
    });

    test('reads, positions and the end of file behave like dart:io', () {
      final file = File('${temp.path}/bytes.bin')
        ..writeAsBytesSync(List.generate(1000, (i) => i % 251));
      final reader = _readerFor(file);
      addTearDown(reader.close);
      final ours = DescriptorFile(reader).openSync();
      final theirs = file.openSync();
      addTearDown(theirs.closeSync);
      for (final (position, count) in [
        (0, 10),
        (995, 10),
        (1000, 4),
        (2000, 4),
        (17, 0),
      ]) {
        ours.setPositionSync(position);
        theirs.setPositionSync(position);
        expect(ours.readSync(count), theirs.readSync(count));
        expect(ours.positionSync(), theirs.positionSync());
      }
      final a = List<int>.filled(20, -1);
      final b = List<int>.filled(20, -1);
      ours.setPositionSync(990);
      theirs.setPositionSync(990);
      expect(ours.readIntoSync(a, 5), theirs.readIntoSync(b, 5));
      expect(a, b);
      expect(ours.lengthSync(), 1000);
      ours.closeSync();
      expect(() => ours.readSync(1), throwsA(isA<FileSystemException>()));
    });
  });

  group('descriptor ownership', () {
    test('closing views and a non-owning reader keeps the fd open', () async {
      final file = _fixtures().first;
      final fd = _openFd(file.path);
      addTearDown(() => _close(fd));
      final length = file.lengthSync();

      final borrowed = FdReader(fd, length: length);
      DescriptorFile(borrowed).openSync().closeSync();
      await FdChunkReader(borrowed).close();
      borrowed.close();
      expect(
        () => borrowed.readExactly(0, 1),
        throwsA(
          isA<FdReadException>().having(
            (e) => e.kind,
            'kind',
            FdReadErrorKind.closed,
          ),
        ),
      );

      final again = FdReader(fd, length: length);
      addTearDown(again.close);
      expect(again.readExactly(0, length), file.readAsBytesSync());
    });

    test('an owning reader closes its fd', () {
      // The close call itself is recorded: reading the number again to see
      // EBADF races with other threads that may reuse it.
      final file = _fixtures().first;
      final fd = _openFd(file.path);
      final sys = _FlakySyscalls();
      FdReader(
        fd,
        length: file.lengthSync(),
        ownsFd: true,
        syscalls: sys,
      ).close();
      expect(sys.closed, [fd]);
    });
  });

  group('errors and edge cases', () {
    test('a negative fd is rejected', () {
      expect(
        () => FdReader(-1, length: 1),
        throwsA(
          isA<FdReadException>().having(
            (e) => e.kind,
            'kind',
            FdReadErrorKind.badDescriptor,
          ),
        ),
      );
    });

    test('a write-only fd is a bad descriptor for reading', () {
      final file = File('${temp.path}/wo.bin')..writeAsBytesSync([1, 2, 3]);
      final sys = LibcFdSyscalls.instance;
      final bytes = Uint8List.fromList([...file.path.codeUnits, 0]);
      final cPath = sys.allocate(bytes.length);
      cPath.asTypedList(bytes.length).setAll(0, bytes);
      final fd = _open(cPath, 1); // O_WRONLY
      sys.free(cPath);
      expect(fd, greaterThanOrEqualTo(0));
      final reader = FdReader(fd, length: 3, ownsFd: true);
      addTearDown(reader.close);
      expect(
        () => reader.readExactly(0, 1),
        throwsA(
          isA<FdReadException>().having(
            (e) => e.kind,
            'kind',
            FdReadErrorKind.badDescriptor,
          ),
        ),
      );
    });

    test('reads past the end are short, and exact reads say so', () {
      final file = File('${temp.path}/short.bin')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final reader = _readerFor(file);
      addTearDown(reader.close);
      final buffer = Uint8List(10);
      expect(reader.readInto(2, buffer), 2);
      expect(reader.readInto(4, buffer), 0);
      expect(reader.readInto(100, buffer), 0);
      expect(
        () => reader.readExactly(2, 3),
        throwsA(
          isA<FdReadException>().having(
            (e) => e.kind,
            'kind',
            FdReadErrorKind.endOfFile,
          ),
        ),
      );
      expect(() => reader.readInto(-1, buffer), throwsRangeError);
      expect(
        () => FdByteSource(reader).read(2, 3),
        throwsA(isA<MalformedChapterData>()),
      );
    });

    test('a file that shrank after it was opened is a short read', () {
      final file = File('${temp.path}/shrinks.bin')
        ..writeAsBytesSync(List.filled(100, 7));
      final reader = FdReader(_openFd(file.path), length: 100, ownsFd: true);
      addTearDown(reader.close);
      file.writeAsBytesSync([1, 2]);
      expect(reader.readInto(0, Uint8List(100)), 2);
      expect(
        () => FdByteSource(reader).read(0, 50),
        throwsA(isA<MalformedChapterData>()),
      );
    });

    test('interrupted calls are retried and short reads continued', () {
      final file = File('${temp.path}/flaky.bin')
        ..writeAsBytesSync(List.generate(300000, (i) => (i * 7) % 256));
      final flaky = _FlakySyscalls(interruptions: 3, maxChunk: 4093);
      final reader = FdReader(
        _openFd(file.path),
        length: 300000,
        ownsFd: true,
        syscalls: flaky,
      );
      addTearDown(reader.close);
      expect(reader.readExactly(0, 300000), file.readAsBytesSync());
      expect(flaky.preadCalls, greaterThan(300000 ~/ 4093));
    });

    test('a signal storm gives up with an error', () {
      final file = File('${temp.path}/storm.bin')..writeAsBytesSync([1]);
      final reader = FdReader(
        _openFd(file.path),
        length: 1,
        ownsFd: true,
        syscalls: _FlakySyscalls(interruptions: 1000),
      );
      addTearDown(reader.close);
      expect(
        () => reader.readExactly(0, 1),
        throwsA(
          isA<FdReadException>()
              .having((e) => e.kind, 'kind', FdReadErrorKind.io)
              .having((e) => e.errno, 'errno', eintr),
        ),
      );
    });

    test('hashes of a multi-window file match the path hashes', () async {
      final random = Random(42);
      final file = File('${temp.path}/mid.bin')
        ..writeAsBytesSync(List.generate(400000, (_) => random.nextInt(256)));
      final reader = _readerFor(file);
      addTearDown(reader.close);
      const fs = IoImportFileSystem();
      expect(
        await partialContentHashOf(FdChunkReader(reader), 400000),
        await partialContentHash(fs, file.path, 400000),
      );
      expect(
        await fullContentHashOf(
          FdChunkReader(reader),
          400000,
          chunkSize: 100000,
        ),
        await fullContentHash(fs, file.path, 400000, chunkSize: 100000),
      );
    });

    test('offsets beyond 4 GB are read correctly', () async {
      const fiveGb = 5 * 1024 * 1024 * 1024;
      const marker = 4 * 1024 * 1024 * 1024 + 123;
      final file = File('${temp.path}/sparse.bin');
      final writer = file.openSync(mode: FileMode.write);
      writer
        ..setPositionSync(marker)
        ..writeFromSync([0xCA, 0xFE, 0xBA, 0xBE])
        ..setPositionSync(fiveGb - 2)
        ..writeFromSync([0xEE, 0xFF])
        ..closeSync();
      addTearDown(file.deleteSync);
      expect(file.lengthSync(), fiveGb);

      final reader = _readerFor(file);
      addTearDown(reader.close);
      expect(reader.length, fiveGb);
      expect(reader.readExactly(marker - 1, 6), [0, 0xCA, 0xFE, 0xBA, 0xBE, 0]);
      expect(FdByteSource(reader).read(fiveGb - 2, 2), [0xEE, 0xFF]);
      final handle = DescriptorFile(reader).openSync()..setPositionSync(marker);
      expect(handle.readSync(4), [0xCA, 0xFE, 0xBA, 0xBE]);
      expect(handle.positionSync(), marker + 4);
      handle.setPositionSync(fiveGb - 1);
      expect(handle.readSync(10), [0xFF]);
      expect(
        await partialContentHashOf(FdChunkReader(reader), fiveGb),
        await partialContentHash(const IoImportFileSystem(), file.path, fiveGb),
      );
    });
  });

  group('MetadataReader.read with an explicit format', () {
    test('a file without an extension reads with the format given', () async {
      final copy = File('${temp.path}/no-extension')
        ..writeAsBytesSync(File('$_audioDir/tagged.m4b').readAsBytesSync());
      await expectLater(
        tagReader.read(copy.path),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.unsupportedFormat,
          ),
        ),
      );
      final metadata = await tagReader.read(copy.path, format: AudioFormat.m4b);
      expect(metadata, await tagReader.read('$_audioDir/tagged.m4b'));
    });
  });
}
