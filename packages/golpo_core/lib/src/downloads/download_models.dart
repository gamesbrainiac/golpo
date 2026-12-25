/// Value types of the persisted download queue. They hold what the scheduler
/// and the Downloads tab read; no URL, header, key or token (design D9, D10,
/// D12).
library;

import '../../library/db/tables.dart'
    show DownloadEntryState, DownloadFileState, DownloadKind;

/// One persisted download entry (a title).
final class DownloadEntry {
  const DownloadEntry({
    required this.id,
    required this.kind,
    required this.bookId,
    required this.pluginId,
    required this.itemId,
    required this.title,
    required this.state,
    required this.queueOrder,
    required this.cellularOnce,
    required this.enqueuedAt,
    required this.updatedAt,
    this.targetBookId,
    this.author,
    this.stateReason,
    this.attentionFix,
    this.encryptionScheme,
    this.metadataJson,
    this.finishedAt,
  });

  /// Entry id; names the entry's part-file directory.
  final String id;

  /// Audiobook or text.
  final DownloadKind kind;

  /// The book id assigned at enqueue (unique).
  final String bookId;

  /// The existing book a text entry is for; null for an audiobook.
  final String? targetBookId;

  /// The plugin that supplied the title.
  final String pluginId;

  /// The title's id at the plugin.
  final String itemId;

  /// Display title when enqueued.
  final String title;

  /// Display author when enqueued.
  final String? author;

  /// Where the entry stands.
  final DownloadEntryState state;

  /// Stable code of why it is waiting or needs attention.
  final String? stateReason;

  /// Stable code of the fix offered for needs-attention.
  final String? attentionFix;

  /// First-in-first-out position; ascending among live entries.
  final int queueOrder;

  /// One-time "Download now on cellular".
  final bool cellularOnce;

  /// Content-key scheme name (the key is in secure storage); null when the
  /// files are not encrypted.
  final String? encryptionScheme;

  /// JSON for hand-off after a restart (chapters, metadata).
  final String? metadataJson;

  /// When it was enqueued (UTC).
  final DateTime enqueuedAt;

  /// When it last changed (UTC).
  final DateTime updatedAt;

  /// When it was handed off (UTC); null before.
  final DateTime? finishedAt;
}

/// One persisted file of an entry.
final class DownloadFileEntry {
  const DownloadFileEntry({
    required this.entryId,
    required this.ordinal,
    required this.state,
    required this.sizeBytes,
    required this.mimeType,
    required this.bytesDone,
    required this.attempts,
    required this.updatedAt,
    this.sha256,
    this.etag,
    this.lastModified,
    this.errorCode,
  });

  /// The owning entry.
  final String entryId;

  /// Position among the entry's files, from 0.
  final int ordinal;

  /// Where the file stands.
  final DownloadFileState state;

  /// Expected size of the transferred bytes.
  final int sizeBytes;

  /// Expected SHA-256 (lower-case hex) of the transferred bytes, if any.
  final String? sha256;

  /// The descriptor's MIME type.
  final String mimeType;

  /// Bytes at the last flush. Advisory: the part file's length is the truth.
  final int bytesDone;

  /// `ETag` of the last response, for `If-Range`.
  final String? etag;

  /// `Last-Modified` of the last response, the `If-Range` fallback.
  final String? lastModified;

  /// Attempts so far.
  final int attempts;

  /// Stable code of the last failure.
  final String? errorCode;

  /// When the file last changed (UTC).
  final DateTime updatedAt;
}

/// An entry with its files in order.
final class DownloadRecord {
  const DownloadRecord(this.entry, this.files);

  /// The entry.
  final DownloadEntry entry;

  /// Its files, ordered by ordinal.
  final List<DownloadFileEntry> files;
}

/// What the descriptor says about one file, as stored at enqueue.
final class NewDownloadFile {
  const NewDownloadFile({
    required this.sizeBytes,
    required this.mimeType,
    this.sha256,
  });

  /// Expected size of the transferred bytes.
  final int sizeBytes;

  /// The descriptor's MIME type.
  final String mimeType;

  /// Expected SHA-256 (lower-case hex), if the descriptor has one.
  final String? sha256;
}

/// A new value for a column that may be set to null: [Patch.set] with a null
/// value clears it, and a field left `null` in a patch is not touched.
final class Patch<T> {
  const Patch.set(this.value);

  /// The new value; may be null.
  final T? value;
}

/// A change to an entry; only the fields given are written.
final class DownloadEntryPatch {
  const DownloadEntryPatch({
    this.state,
    this.stateReason,
    this.attentionFix,
    this.cellularOnce,
    this.metadataJson,
    this.finishedAt,
    this.enqueuedAt,
  });

  /// A new `enqueued_at` (only "Try again" on a preparing entry restarts
  /// the 30 minute cap this way).
  final DateTime? enqueuedAt;

  final DownloadEntryState? state;
  final Patch<String>? stateReason;
  final Patch<String>? attentionFix;
  final bool? cellularOnce;
  final Patch<String>? metadataJson;
  final Patch<DateTime>? finishedAt;
}

/// A change to one file of an entry; only the fields given are written.
final class DownloadFilePatch {
  const DownloadFilePatch(
    this.ordinal, {
    this.state,
    this.bytesDone,
    this.etag,
    this.lastModified,
    this.attempts,
    this.errorCode,
    this.sizeBytes,
  });

  /// The file to change.
  final int ordinal;

  final DownloadFileState? state;
  final int? bytesDone;
  final Patch<String>? etag;
  final Patch<String>? lastModified;
  final int? attempts;
  final Patch<String>? errorCode;

  /// The real length of a file that was enqueued with an unknown size.
  final int? sizeBytes;
}
