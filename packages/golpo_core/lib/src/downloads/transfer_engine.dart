/// What the manager asks of a byte mover and what it hears back (design D8).
/// The Dart range engine (task 3.6) and the native engines implement it; the
/// manager never touches HTTP.
library;

import '../plugins/domain_allowlist.dart';

/// One file to transfer.
final class TransferRequest {
  const TransferRequest({
    required this.entryId,
    required this.ordinal,
    required this.url,
    required this.partFile,
    required this.expectedBytes,
    required this.allowlist,
    this.offset = 0,
    this.headers = const {},
    this.etag,
    this.lastModified,
    this.maxBytesWhenUnknown,
  });

  /// The entry, and the file's position in it: together the transfer's id.
  final String entryId;
  final int ordinal;

  /// Where to fetch from (HTTPS, on [allowlist]).
  final Uri url;

  /// Path of the part file; the engine appends to it and its length is the
  /// truth about how many bytes there are.
  final String partFile;

  /// The descriptor's `sizeBytes`; more bytes than this abort the transfer.
  final int expectedBytes;

  /// Set only by the manager for the one file of a `text` entry whose size
  /// the plugin did not give ([expectedBytes] is then zero): the most bytes
  /// it may transfer, ending with the response. Null: an unknown size is not
  /// allowed, and a zero [expectedBytes] aborts at the first byte.
  final int? maxBytesWhenUnknown;

  /// Hosts the url and every redirect must stay on.
  final DomainAllowlist allowlist;

  /// Bytes already in [partFile]; the engine asks for `Range: bytes=<offset>-`.
  final int offset;

  /// Descriptor headers; sent to [url]'s host only.
  final Map<String, String> headers;

  /// Validators from the last response, for `If-Range`.
  final String? etag;
  final String? lastModified;

  /// The id the engine reports events under.
  String get id => '$entryId/$ordinal';
}

/// Why a transfer stopped.
enum TransferFailureKind {
  /// Connection error or timeout; retry with backoff.
  network,

  /// 5xx or another transient server answer; retry with backoff.
  server,

  /// 401, 403 or 410: the link is no longer good; refresh the descriptor.
  linkRejected,

  /// 404 or another permanent answer; no retry helps.
  notFound,

  /// A redirect or address the security policy refuses.
  unsafeLink,

  /// More bytes arrived than declared; the part file is discarded.
  tooMuchData,

  /// The device ran out of space.
  storageFull,

  /// Anything else.
  unknown,
}

/// What an engine reports for a transfer.
sealed class TransferEvent {
  const TransferEvent(this.id);

  /// [TransferRequest.id].
  final String id;
}

/// Bytes are moving: [bytesDone] is the part file's length now.
final class TransferProgress extends TransferEvent {
  const TransferProgress(
    super.id, {
    required this.bytesDone,
    this.etag,
    this.lastModified,
  });

  final int bytesDone;
  final String? etag;
  final String? lastModified;
}

/// The server did not honour the range or the validator changed: the part
/// file was truncated and the transfer starts again from zero.
final class TransferRestarted extends TransferEvent {
  const TransferRestarted(super.id);
}

/// Every byte is in the part file and its length equals the request's
/// `expectedBytes` (checked by the engine). Hash and decryption are the
/// manager's next steps.
final class TransferCompleted extends TransferEvent {
  const TransferCompleted(super.id, {required this.bytes});

  final int bytes;
}

/// The transfer stopped for [kind]; the part file is kept unless [kind] is
/// [TransferFailureKind.tooMuchData].
final class TransferFailed extends TransferEvent {
  const TransferFailed(super.id, this.kind, {this.detail});

  final TransferFailureKind kind;

  /// Diagnostic text; never a URL, header or key.
  final String? detail;
}

/// The byte mover. One transfer per file; the manager runs files of an entry
/// one at a time and at most two entries at once.
abstract interface class TransferEngine {
  /// Events of every transfer, in order per transfer. Broadcast.
  Stream<TransferEvent> get events;

  /// Starts (or resumes, when `request.offset > 0`) the transfer. Returns
  /// once it is accepted; results arrive on [events]. Starting an id that is
  /// already running is a [StateError].
  Future<void> start(TransferRequest request);

  /// Stops the transfer and keeps the part file. No event follows. Unknown
  /// ids are ignored.
  Future<void> pause(String id);

  /// Stops the transfer and deletes its part file. No event follows. Unknown
  /// ids are ignored.
  Future<void> cancel(String id);
}
