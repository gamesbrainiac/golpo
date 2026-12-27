import 'dart:typed_data';

import '../import/folder_plan.dart';

/// Why a document call failed (add-library design L1, L3).
enum DocumentErrorKind {
  /// The persisted grant that covered the document is gone.
  revoked,

  /// The document no longer exists (deleted, moved or renamed).
  notFound,

  /// The document is virtual or not a seekable regular file, so it cannot
  /// be read in place; the import copies it once instead (Q2), through [openStream].
  notSeekable,

  /// The file is there, but its content is only in a cloud service (iOS:
  /// iCloud Drive), so it cannot be read until the user downloads it.
  /// `stat` answers for such a file; `open` fails with this.
  notDownloaded,

  /// A folder listing went over the depth or entry limit.
  limitExceeded,

  /// Anything else (provider failure, bad arguments).
  other,
}

/// A failed document call.
final class DocumentException implements Exception {
  const DocumentException(this.kind, [this.message = '']);

  final DocumentErrorKind kind;
  final String message;

  @override
  String toString() => 'DocumentException(${kind.name}): $message';
}

/// A persisted, read-only grant: one document or one whole tree. On iOS it
/// is a security-scoped bookmark, `bookmark:<id>` (design L11).
final class DocumentGrant {
  const DocumentGrant(this.uri, {this.persistedAtMs});

  final String uri;

  /// When the system persisted it (milliseconds since the epoch), if known.
  final int? persistedAtMs;

  @override
  bool operator ==(Object other) =>
      other is DocumentGrant &&
      other.uri == uri &&
      other.persistedAtMs == persistedAtMs;

  @override
  int get hashCode => Object.hash(uri, persistedAtMs);
}

/// One answer of [DocumentAccess.stat]: details, or the [error] kind.
final class DocumentStat {
  const DocumentStat.ok({
    required this.uri,
    required String this.displayName,
    required this.sizeBytes,
    this.lastModifiedMs,
    this.flags = 0,
    this.mimeType,
    this.downloaded = true,
  }) : error = null,
       message = '';

  const DocumentStat.failed(
    this.uri,
    DocumentErrorKind this.error, [
    this.message = '',
  ]) : displayName = null,
       sizeBytes = null,
       lastModifiedMs = null,
       flags = 0,
       mimeType = null,
       downloaded = true;

  final String uri;
  final String? displayName;
  final int? sizeBytes;
  final int? lastModifiedMs;

  /// `DocumentsContract.Document.COLUMN_FLAGS` bits.
  final int flags;
  final String? mimeType;

  /// False for a file whose content is only in a cloud service (iOS): it is
  /// there, but [DocumentAccess.open] refuses it until the user downloads it.
  /// Asking never starts a download.
  final bool downloaded;
  final DocumentErrorKind? error;
  final String message;

  bool get isOk => error == null;

  /// Whether the content can be read now.
  bool get isReadable => isOk && downloaded;
}

/// One child found by [DocumentAccess.listTree].
final class DocumentEntry {
  const DocumentEntry({
    required this.uri,
    required this.displayName,
    required this.relativePath,
    required this.isDirectory,
    this.sizeBytes,
    this.lastModifiedMs,
    this.mimeType,
  });

  /// Document URI built with `buildDocumentUriUsingTree`, readable through
  /// the tree's grant.
  final String uri;
  final String displayName;

  /// Display path below the tree, `/`-separated (`Disc 1/01.mp3`).
  final String relativePath;
  final bool isDirectory;
  final int? sizeBytes;
  final int? lastModifiedMs;
  final String? mimeType;
}

/// An open read-only descriptor (design L3). Read it with `pread(fd, ...)`;
/// give [handle] back to [DocumentAccess.close].
final class OpenedDocument {
  const OpenedDocument({
    required this.handle,
    required this.fd,
    required this.sizeBytes,
  });

  final int handle;
  final int fd;
  final int sizeBytes;
}

/// A document read from front to back (no seeking), for documents that
/// cannot be read in place (a pipe, a virtual document): see
/// [DocumentAccess.openStream]. The bytes go straight from the provider to
/// the caller; nothing is cached.
abstract interface class DocumentByteStream {
  /// Reads up to [length] bytes into the start of [buffer] and returns how
  /// many were read; 0 means the end of the document. Throws
  /// [DocumentException].
  Future<int> readInto(Uint8List buffer, int length);

  /// Releases the stream; closing twice is harmless.
  Future<void> close();
}

/// Read-only access to documents the user granted through the system
/// picker (design L1). Never writes and never deletes a document.
abstract interface class DocumentAccess {
  /// Every grant the system still holds for the app.
  Future<List<DocumentGrant>> persistedGrants();

  /// Takes (or verifies) a persistent read grant for [uri].
  /// Throws [DocumentException] (`revoked`, `notFound`, `other`).
  Future<void> takeGrant(String uri);

  /// Releases the grant on [uri]; releasing an absent grant is not an error.
  Future<void> releaseGrant(String uri);

  /// Details of each of [uris], in order; failures come back per entry.
  Future<List<DocumentStat>> stat(List<String> uris);

  /// Every file and folder below [treeUri], recursively, depth first in
  /// provider order, within [limits].
  Future<List<DocumentEntry>> listTree(
    String treeUri, {
    FolderImportLimits limits = const FolderImportLimits(),
  });

  /// Opens [uri] read-only. Throws [DocumentException]; a non-seekable or
  /// virtual document is `notSeekable`.
  Future<OpenedDocument> open(String uri);

  /// Opens [uri] for a single sequential read, whatever kind of document it
  /// is (the fallback for a `notSeekable` one: the app copies it once into
  /// its storage, owner answer Q2). Throws [DocumentException].
  Future<DocumentByteStream> openStream(String uri);

  /// Closes a descriptor from [open]; closing twice is harmless.
  Future<void> close(int handle);
}
