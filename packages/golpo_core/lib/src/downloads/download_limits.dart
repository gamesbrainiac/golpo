/// Size limits the manager puts on a validated download descriptor (spec
/// "Persistent download queue", scenario "Descriptor limits"; design D8).
///
/// These are tighter than the plugin contract's own bounds
/// (`ContractLimits.maxDownloadFiles`, `maxDownloadBytes`): the contract keeps
/// a hostile descriptor from being parsed at all, these keep an honest but
/// absurd one off the device. "GB" is read as GiB (2^30 bytes), the same
/// reading the contract uses for its other sizes; the boundary itself is
/// allowed (a file of exactly 4 GiB passes, 4 GiB + 1 byte is rejected).
library;

import '../plugins/contracts/download_descriptor.dart';

/// The numeric limits of a download.
abstract final class DownloadLimits {
  /// Most files in one entry.
  static const maxFiles = 500;

  /// Largest single file: 4 GiB.
  static const maxFileBytes = 4294967296;

  /// Largest total of all files of one entry: 20 GiB.
  static const maxTotalBytes = 21474836480;

  /// The stable code every limit breach is rejected with.
  static const rejectionCode = 'invalid-descriptor';

  /// Titles transferring at once (spec "Concurrency limit").
  static const maxActiveEntries = 2;

  /// Shortest time between two writes of a file's progress (`bytes_done`) to
  /// the database. The part file's length is the truth (design D9), so a
  /// crash loses at most this much advisory progress, never bytes.
  static const progressFlushInterval = Duration(seconds: 1);

  // Range transfers (task 3.6, `HttpRangeEngine`, `transferRetryDelay`).
  // The design names only "up to 5 retries with exponential backoff"; the
  // rest are this task's choices.

  /// Retries of one file after transient failures (network, 5xx, 408,
  /// 429) before it fails; the count starts again when an attempt wrote
  /// bytes.
  static const maxTransferRetries = 5;

  /// The first retry's wait; each further retry doubles it (2, 4, 8, 16,
  /// 32 s).
  static const transferRetryBase = Duration(seconds: 2);

  /// The longest backoff wait.
  static const transferRetryMaxDelay = Duration(seconds: 60);

  /// The longest `Retry-After` (429, 503) waited for; a longer one fails
  /// the file at once instead of parking it.
  static const maxRetryAfter = Duration(minutes: 5);

  /// Restarts from zero (range ignored, validator changed, 416) of one file
  /// per start before it fails as a server error.
  static const maxTransferRestarts = 3;

  /// Redirect hops of one request.
  static const maxTransferRedirects = 5;

  /// Longest wait for a connection.
  static const transferConnectTimeout = Duration(seconds: 30);

  /// Longest wait for the name lookup of one hop (task 3.7); a lookup that
  /// takes longer counts as a network error and is retried.
  static const transferDnsTimeout = Duration(seconds: 10);

  /// Most addresses of one DNS answer that are tried when connecting
  /// (task 3.7). Every address of the answer is vetted, and one that is not
  /// public refuses the hop, whether or not it would have been tried.
  static const maxTransferResolvedAddresses = 16;

  /// The only port a transfer connects to: HTTPS's default (task 3.7).
  static const transferHttpsPort = 443;

  /// Times a file whose size or SHA-256 is wrong is downloaded again before
  /// it fails as "File failed verification" (task 3.8). Separate from the
  /// transfer retry schedule above.
  static const maxVerificationRetries = 1;

  /// Bytes read per chunk while verifying a part file (task 3.8).
  static const verifyChunkBytes = 256 * 1024;

  /// How long a verification worker may take to stop after the manager lets
  /// go of it before its isolate is killed.
  static const verifyStopGrace = Duration(seconds: 2);

  /// Longest entry id `DownloadPaths` accepts as a directory name (task
  /// 3.7); host-generated ids are UUIDs of 36 characters.
  static const maxEntryIdLength = 64;

  /// Longest silence while a body is arriving before the connection counts
  /// as dropped.
  static const transferIdleTimeout = Duration(seconds: 60);

  /// Free space required beyond an entry's remaining bytes, in percent
  /// (spec "Storage checks", task 3.11).
  static const storageMarginPercent = 10;

  /// Progress events of a transfer: at most one per this many bytes or this
  /// much time, whichever comes first (and at every response and the end).
  static const transferProgressBytes = 4 * 1024 * 1024;
  static const transferProgressInterval = Duration(milliseconds: 500);
}

/// Which limit a descriptor broke.
enum DownloadLimitViolation {
  /// No files at all.
  noFiles('This download has no files.'),

  /// More than [DownloadLimits.maxFiles] files.
  tooManyFiles('This download has too many files.'),

  /// One file over [DownloadLimits.maxFileBytes].
  fileTooLarge('This download has a file that is too large.'),

  /// All files together over [DownloadLimits.maxTotalBytes].
  totalTooLarge('This download is too large.');

  const DownloadLimitViolation(this.userMessage);

  /// Plain text for the user; the spec words only the code, so these say
  /// what is wrong without naming a number.
  final String userMessage;

  /// The code the manager rejects the descriptor with.
  String get code => DownloadLimits.rejectionCode;
}

/// The first limit that [fileSizes] (bytes, in order) breaks, or null.
/// Checked in the order count, one file, total, so the cheapest test wins.
DownloadLimitViolation? checkDownloadSizes(List<int> fileSizes) {
  if (fileSizes.isEmpty) return DownloadLimitViolation.noFiles;
  if (fileSizes.length > DownloadLimits.maxFiles) {
    return DownloadLimitViolation.tooManyFiles;
  }
  var total = 0;
  for (final size in fileSizes) {
    if (size > DownloadLimits.maxFileBytes) {
      return DownloadLimitViolation.fileTooLarge;
    }
    total += size;
  }
  if (total > DownloadLimits.maxTotalBytes) {
    return DownloadLimitViolation.totalTooLarge;
  }
  return null;
}

/// [checkDownloadSizes] on the sizes of [descriptor]'s files.
DownloadLimitViolation? checkDownloadDescriptor(
  DownloadDescriptor descriptor,
) => checkDownloadSizes([for (final f in descriptor.files) f.sizeBytes]);
