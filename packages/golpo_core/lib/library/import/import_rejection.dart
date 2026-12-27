/// Why a file was rejected, and the checks that reject it before any copy.
library;

import 'dart:typed_data';

import '../metadata_reader.dart';
import 'import_file_system.dart';
import 'import_models.dart';
import 'import_pipeline.dart';

/// Why a file could not be imported. Stable: store, compare and localise by
/// [name]; [label] is the English wording shown to the user.
enum RejectionReason {
  /// The extension is not a supported audio format.
  unsupportedFormat('unsupported'),

  /// The extension is supported but the content is not that format (for
  /// example a text file named `.mp3`). The spec words every unreadable
  /// header as "unreadable audio".
  contentMismatch('unreadable audio'),

  /// The audio is corrupt or truncated.
  unreadableAudio('unreadable audio'),

  /// The file has no bytes.
  emptyFile('empty file'),

  /// The file vanished between selection and import.
  fileMissing('file not found'),

  /// The file is only in a cloud service, not on the device (iOS).
  notDownloaded(
    'still in iCloud or another cloud service; '
    'download it in the Files app, then add it again',
  ),

  /// The file exists but cannot be read (permissions, not a regular file).
  unreadableSource('file cannot be read'),

  /// A folder holds no supported audio file anywhere inside.
  noAudioFound('no audio found'),

  /// A folder is nested too deeply or holds too many entries to import.
  folderTooLarge('folder too large or too deep'),

  /// The device ran out of space.
  storageFull('not enough storage'),

  /// A zip archive is corrupt, truncated, password protected or uses a zip
  /// feature Golpo does not read.
  unreadableArchive('unreadable archive'),

  /// A zip archive is over the entry-count or size limits, or expands like
  /// a zip bomb.
  archiveTooLarge('archive too large'),

  /// The system would not keep the permission to read a picked file in
  /// place (design L1), so the file was not added.
  accessLost('Golpo could not keep access to this file'),

  /// Golpo already keeps as many single-file permissions as the platform
  /// allows (design L2); the folder entry point needs only one.
  grantLimit(
    'Golpo cannot keep access to more single files; '
    'add their folder with "Folder" instead',
  ),

  /// Any other failure while copying or saving the book.
  otherError('could not be imported');

  const RejectionReason(this.label);

  /// Short user-presentable reason, never raw exception text or a path.
  final String label;

  /// The reason for [failure].
  static RejectionReason fromFailure(ImportFailure failure) =>
      switch (failure.kind) {
        ImportFailureKind.unsupportedFormat => unsupportedFormat,
        ImportFailureKind.contentMismatch => contentMismatch,
        ImportFailureKind.emptyFile => emptyFile,
        ImportFailureKind.sourceMissing => fileMissing,
        ImportFailureKind.sourceNotDownloaded => notDownloaded,
        ImportFailureKind.sourceUnreadable => unreadableSource,
        ImportFailureKind.storageFull => storageFull,
        ImportFailureKind.metadataUnreadable =>
          switch (failure.metadataErrorKind) {
            MetadataReadErrorKind.unsupportedFormat => unsupportedFormat,
            MetadataReadErrorKind.fileNotFound => fileMissing,
            _ => unreadableAudio,
          },
        _ => otherError,
      };
}

const _sniffBytes = 4096;

/// Whether the first bytes of a file fit [format]. A cheap check; the tag
/// reader still has the last word.
bool headerMatchesFormat(AudioFormat format, Uint8List head) {
  bool at(int offset, String text) {
    if (head.length < offset + text.length) return false;
    for (var i = 0; i < text.length; i++) {
      if (head[offset + i] != text.codeUnitAt(i)) return false;
    }
    return true;
  }

  final id3 = at(0, 'ID3');
  switch (format) {
    case AudioFormat.mp3:
      if (id3) return true;
      for (var i = 0; i + 1 < head.length; i++) {
        if (head[i] == 0xFF && (head[i + 1] & 0xE0) == 0xE0) return true;
      }
      return false;
    case AudioFormat.aac:
      return id3 ||
          (head.length > 1 && head[0] == 0xFF && (head[1] & 0xF0) == 0xF0);
    case AudioFormat.m4a:
    case AudioFormat.m4b:
      return at(4, 'ftyp');
    case AudioFormat.flac:
      return id3 || at(0, 'fLaC');
    case AudioFormat.opus:
      return at(0, 'OggS');
    case AudioFormat.wav:
      return at(0, 'RIFF') && at(8, 'WAVE');
  }
}

/// Rejects empty, mis-typed and unreadable files before anything is copied:
/// plug [check] into [ImportHooks.validateFile].
///
/// A file whose header is fine but whose audio the tag reader cannot parse
/// (a truncated file) is caught by the reader's typed failure, still before
/// the copy. Anything that only fails after the copy is cleaned up by the
/// pipeline itself.
final class ImportPreflight {
  ImportPreflight({
    required ImportFileSystem fileSystem,
    required MetadataReader metadataReader,
  }) : _fs = fileSystem,
       _reader = metadataReader;

  final ImportFileSystem _fs;
  final MetadataReader _reader;

  /// The hook for [ImportHooks.validateFile].
  ImportFileCheck get check => _check;

  Future<ImportFailure?> _check(ImportSourceFile file) async {
    ImportFailure fail(ImportFailureKind kind, String message) =>
        ImportFailure(kind: kind, message: message, sourcePath: file.path);

    if (file.sizeBytes == 0) {
      return fail(ImportFailureKind.emptyFile, '"${file.fileName}" is empty.');
    }
    final Uint8List head;
    try {
      head = await _readHead(file.path);
    } on ImportIoException catch (e) {
      return fail(
        e.kind == ImportIoErrorKind.notFound
            ? ImportFailureKind.sourceMissing
            : ImportFailureKind.sourceUnreadable,
        '"${file.fileName}" cannot be read.',
      );
    }
    if (!headerMatchesFormat(file.format, head)) {
      return fail(
        ImportFailureKind.contentMismatch,
        '"${file.fileName}" is not a ${file.format.name} file.',
      );
    }
    try {
      await _reader.read(file.path);
    } on MetadataReadException catch (e) {
      return ImportFailure(
        kind: ImportFailureKind.metadataUnreadable,
        message: '"${file.fileName}" is unreadable: ${e.kind.name}.',
        sourcePath: file.path,
        metadataErrorKind: e.kind,
      );
    }
    return null;
  }

  Future<Uint8List> _readHead(String path) async {
    final reader = await _fs.openRead(path);
    try {
      final buffer = Uint8List(_sniffBytes);
      var filled = 0;
      while (filled < _sniffBytes) {
        final chunk = Uint8List(_sniffBytes - filled);
        final n = await reader.readInto(chunk, chunk.length);
        if (n == 0) break;
        buffer.setRange(filled, filled + n, chunk);
        filled += n;
      }
      return Uint8List.sublistView(buffer, 0, filled);
    } finally {
      await reader.close();
    }
  }
}
