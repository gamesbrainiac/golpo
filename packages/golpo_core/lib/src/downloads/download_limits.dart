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
