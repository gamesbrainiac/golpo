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

import '../../library/db/tables.dart' show DownloadKind;
import '../plugins/contracts/download_descriptor.dart';

/// The numeric limits of a download.
abstract final class DownloadLimits {
  /// Most files in one entry.
  static const maxFiles = 500;

  /// Largest single file: 4 GiB.
  static const maxFileBytes = 4294967296;

  /// Largest total of all files of one entry: 20 GiB.
  static const maxTotalBytes = 21474836480;

  /// The `sizeBytes` of a file whose size the plugin did not give. ONLY a
  /// `text` entry of exactly one file may have it (a text descriptor may leave
  /// the size out); every other file must state a size above zero
  /// ([DownloadLimitViolation.fileSizeMissing]). The manager grants the
  /// transfer up to [maxUnknownSizeBytes] explicitly
  /// (`TransferRequest.maxBytesWhenUnknown`), it ends with the response, and
  /// the real length is stored before verification.
  static const unknownFileSize = 0;

  /// Most bytes a file of [unknownFileSize] may transfer: the text limit
  /// (100 MiB, the same as `ContractLimits.maxTextDownloadBytes`).
  static const maxUnknownSizeBytes = 104857600;

  /// The stable code every limit breach is rejected with.
  static const rejectionCode = 'invalid-descriptor';

  /// Titles transferring at once (spec "Concurrency limit").
  static const maxActiveEntries = 2;

  // Preparing a download (add-librivox-debrid task 2.2, design "Waiting for
  // a provider"): `getDownload` failed with `rate-limited` and a
  // `retryAfterSeconds`, so the download step asks again by itself.

  /// Longest the download step keeps asking, counted from the first
  /// `getDownload` call. No call is made at or after it.
  static const downloadPrepareCap = Duration(minutes: 30);

  /// Shortest wait between two `getDownload` calls while preparing (a
  /// smaller `retryAfterSeconds` is raised to it).
  static const downloadPrepareMinWait = Duration(seconds: 10);

  /// Longest wait between two `getDownload` calls while preparing (a larger
  /// `retryAfterSeconds` is lowered to it).
  static const downloadPrepareMaxWait = Duration(seconds: 120);

  /// How long the percent of a preparing download stands still before the
  /// screens also point to the plugin's settings (add-librivox-debrid task
  /// 7.9). Ten polls of 30 seconds: long enough that a slow provider is not
  /// called stuck, far enough before [downloadPrepareCap] to be of use.
  static const downloadPrepareStandstill = Duration(minutes: 5);

  /// Shortest time between two writes of a file's progress (`bytes_done`) to
  /// the database. The part file's length is the truth (design D9), so a
  /// crash loses at most this much advisory progress, never bytes.
  static const progressFlushInterval = Duration(seconds: 1);

  // Play while downloading (task 3.15, `DownloadBookSource`,
  // `DownloadPlaybackHandover`); the design names neither value.

  /// Shortest time between two reports of an unchanged set of complete
  /// files as download progress. Far below the player's 30 s stall timeout
  /// (`PlaybackLimits.waitingStallTimeout`), so only a download that really
  /// stops looks stalled, and far above [progressFlushInterval], so the
  /// player is not woken for every progress write.
  static const playbackProgressInterval = Duration(seconds: 5);

  /// Longest the hand-off waits for the player to move onto the library
  /// copy before the library deletes the staged files. When it runs out the
  /// player is paused instead.
  static const playbackHandoverTimeout = Duration(seconds: 10);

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

  /// Bytes read per chunk while decrypting a part file (task 3.9); memory
  /// stays a small multiple of this whatever the file's length.
  static const decryptChunkBytes = 256 * 1024;

  /// How long a decryption worker may take to stop after the manager lets
  /// go of it before its isolate is killed (task 3.9).
  static const decryptStopGrace = Duration(seconds: 2);

  /// Largest `aes-256-gcm` file (ciphertext and its 16-byte tag): 512 MiB.
  /// `package:pointycastle` 4.0.0's `GCMBlockCipher` writes the ciphertext
  /// length into the tag's length block as 32 bits of bit count, so from
  /// 2^29 ciphertext bytes on its tag differs from standard GCM's and no
  /// such file could ever verify; the descriptor is refused instead of
  /// failing after the transfer (task 3.9).
  static const maxGcmFileBytes = 536870912;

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

  /// `getDownload` calls one entry may make to refresh its descriptor per
  /// run (design D10: "Maximum 3 refreshes per run"; task 3.10). A run ends
  /// when the app stops or the user retries the entry (or signs in). Not
  /// shared with [maxTransferRetries].
  static const maxDescriptorRefreshes = 3;

  /// The wait before calling `getDownload` again after a plugin timeout,
  /// crash or other transient failure of a refresh (task 3.10's choice;
  /// the design names only the cap).
  static const descriptorRefreshRetryDelay = Duration(seconds: 5);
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
  totalTooLarge('This download is too large.'),

  /// An `aes-256-gcm` file over [DownloadLimits.maxGcmFileBytes].
  encryptedFileTooLarge(
    'This download has an encrypted file that is too large.',
  ),

  /// The content key does not fit its files: a GCM file too short to hold
  /// its tag, or an IV missing, misplaced or of the wrong length (the
  /// contract parser refuses these too; a descriptor built in code is
  /// checked again here).
  contentKeyMismatch('This download cannot be unlocked.'),

  /// A `text` entry whose descriptor is not exactly one file.
  textNeedsOneFile('A text is one file.'),

  /// A `text` entry whose descriptor carries a content key or an IV: texts
  /// are never encrypted, and no key is ever kept for one.
  textContentKey('A text cannot be encrypted.'),

  /// A file with no size (zero or less) that is not the one file of a text.
  fileSizeMissing('This download has a file with no size.');

  const DownloadLimitViolation(this.userMessage);

  /// Plain text for the user; the spec words only the code, so these say
  /// what is wrong without naming a number.
  final String userMessage;

  /// The code the manager rejects the descriptor with.
  String get code => DownloadLimits.rejectionCode;
}

/// The first limit that [fileSizes] (bytes, in order) breaks, or null.
/// Checked in the order count, one file, total, so the cheapest test wins.
///
/// A size of zero or less is a violation unless [allowUnknownSize] (the one
/// file of a `text` entry); a negative size never is allowed.
DownloadLimitViolation? checkDownloadSizes(
  List<int> fileSizes, {
  bool allowUnknownSize = false,
}) {
  if (fileSizes.isEmpty) return DownloadLimitViolation.noFiles;
  if (fileSizes.length > DownloadLimits.maxFiles) {
    return DownloadLimitViolation.tooManyFiles;
  }
  var total = 0;
  for (final size in fileSizes) {
    if (size < 0 ||
        (size == DownloadLimits.unknownFileSize &&
            !(allowUnknownSize && fileSizes.length == 1))) {
      return DownloadLimitViolation.fileSizeMissing;
    }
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

/// [checkDownloadSizes] on the sizes of [descriptor]'s files, then its
/// content key (task 3.9): every file has exactly the IV the key's mode
/// asks for, of the scheme's length, and every `aes-256-gcm` file holds at
/// least its tag and one byte and at most [DownloadLimits.maxGcmFileBytes].
/// An unknown scheme cannot get this far: the contract parser refuses it
/// with `unsupported-cipher`.
///
/// Only a [DownloadKind.text] descriptor of exactly one file may leave the
/// size out ([DownloadLimits.unknownFileSize]), and none may carry a content
/// key or an IV. The contract parser of `getTextDownload` refuses the key
/// too; here it is refused however the descriptor was made.
DownloadLimitViolation? checkDownloadDescriptor(
  DownloadDescriptor descriptor, {
  DownloadKind kind = DownloadKind.audiobook,
}) {
  if (kind == DownloadKind.text &&
      (descriptor.contentKey != null ||
          descriptor.files.any((f) => f.iv != null))) {
    return DownloadLimitViolation.textContentKey;
  }
  final sizes = checkDownloadSizes([
    for (final f in descriptor.files) f.sizeBytes,
  ], allowUnknownSize: kind == DownloadKind.text);
  if (sizes != null) return sizes;
  final key = descriptor.contentKey;
  if (key == null) {
    return descriptor.files.any((f) => f.iv != null)
        ? DownloadLimitViolation.contentKeyMismatch
        : null;
  }
  final scheme = key.scheme;
  for (final f in descriptor.files) {
    final iv = f.iv;
    final ivFits = key.perFile
        ? iv != null && iv.length == scheme.ivLength
        : iv == null && key.iv?.length == scheme.ivLength;
    if (!ivFits || f.sizeBytes <= scheme.tagLength) {
      return DownloadLimitViolation.contentKeyMismatch;
    }
    if (scheme.isAuthenticated &&
        f.sizeBytes > DownloadLimits.maxGcmFileBytes) {
      return DownloadLimitViolation.encryptedFileTooLarge;
    }
  }
  return null;
}
