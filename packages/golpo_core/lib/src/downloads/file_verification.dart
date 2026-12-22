/// Size and SHA-256 checking of a transferred file (add-search-and-downloads
/// task 3.8; design D9; downloads spec "Size and checksum verification").
///
/// Pure Dart over a byte stream; the `dart:io` side (`IsolateFileVerifier`,
/// `VerifyingFileFinisher`) is in `downloads_io.dart`.
library;

import 'dart:async';

import 'package:crypto/crypto.dart';

/// What checking one file found.
enum VerifyOutcome {
  /// Length and (when given) SHA-256 are right.
  match,

  /// Fewer bytes than declared.
  short,

  /// More bytes than declared.
  long,

  /// The length is right, the SHA-256 is not.
  hashMismatch,

  /// The file could not be read (missing, disk error).
  unreadable,

  /// Checking was stopped before it finished.
  stopped;

  /// The bytes are wrong: the file is discarded and downloaded again.
  bool get isMismatch => this == short || this == long || this == hashMismatch;
}

/// One file to check. Sendable to an isolate.
final class VerifyJob {
  const VerifyJob({
    required this.path,
    required this.sizeBytes,
    this.sha256,
    this.chunkBytes = 256 * 1024,
  });

  /// The part file.
  final String path;

  /// Declared length of the transferred bytes.
  final int sizeBytes;

  /// Declared SHA-256 as hex (either case), or null when the descriptor has
  /// none.
  final String? sha256;

  /// Bytes read per chunk.
  final int chunkBytes;
}

/// Checks a file against its declaration.
abstract interface class FileVerifier {
  /// Reads the file once and reports. [stop] completing ends the work early
  /// with [VerifyOutcome.stopped].
  Future<VerifyOutcome> check(VerifyJob job, {Future<void>? stop});
}

/// Checks [bytes] against [sizeBytes] and [sha256Hex] (null: size only),
/// reading the stream once. Stops at the first byte past [sizeBytes], so a
/// body that is too long is never hashed to the end. [isStopped] is read
/// between chunks. Memory does not depend on the length.
Future<VerifyOutcome> verifyByteStream(
  Stream<List<int>> bytes, {
  required int sizeBytes,
  String? sha256Hex,
  bool Function()? isStopped,
}) async {
  final sink = _DigestCatcher();
  final hasher = sha256.startChunkedConversion(sink);
  var length = 0;
  await for (final chunk in bytes) {
    if (isStopped?.call() ?? false) return VerifyOutcome.stopped;
    length += chunk.length;
    if (length > sizeBytes) return VerifyOutcome.long;
    if (sha256Hex != null) hasher.add(chunk);
  }
  if (length < sizeBytes) return VerifyOutcome.short;
  if (sha256Hex == null) return VerifyOutcome.match;
  hasher.close();
  return constantTimeHexEquals(sink.digest!.toString(), sha256Hex)
      ? VerifyOutcome.match
      : VerifyOutcome.hashMismatch;
}

/// Whether the hex strings [a] and [b] are equal ignoring case, in time that
/// depends only on their length.
bool constantTimeHexEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= _lower(a.codeUnitAt(i)) ^ _lower(b.codeUnitAt(i));
  }
  return diff == 0;
}

int _lower(int unit) => unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit;

final class _DigestCatcher implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
