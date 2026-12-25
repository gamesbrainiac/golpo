/// The free-space estimate used before a companion text is linked (add-companion-texts
/// spec "Storage accounting"; task 1.10). Pure: no I/O.
library;

import 'limits.dart';

/// The formats a text can be stored in, for the space estimate only.
enum CompanionSpaceFormat { epub, mobi, txt }

/// Bytes a link of a source file of [sourceBytes] needs free: the stored
/// original (a copy of the file) plus the expected converted cache plus
/// [CompanionTextLimits.spaceMarginBytes].
///
/// The cache is a share of the original that depends on [format]:
/// `CompanionTextLimits.epubConvertedPercent`, `mobiConvertedPercent` or
/// `txtConvertedPercent` (`unknownConvertedPercent`, the worst factor, when the
/// format is not yet known, as at the very start of an ingest, before the file
/// is sniffed).
int textSpaceNeededBytes({
  required int sourceBytes,
  CompanionSpaceFormat? format,
}) {
  final percent = switch (format) {
    CompanionSpaceFormat.epub => CompanionTextLimits.epubConvertedPercent,
    CompanionSpaceFormat.mobi => CompanionTextLimits.mobiConvertedPercent,
    CompanionSpaceFormat.txt => CompanionTextLimits.txtConvertedPercent,
    null => CompanionTextLimits.unknownConvertedPercent,
  };
  final converted = (sourceBytes * percent + 99) ~/ 100;
  return sourceBytes + converted + CompanionTextLimits.spaceMarginBytes;
}

/// The answer of [checkFreeSpace].
sealed class FreeSpaceCheck {
  const FreeSpaceCheck();

  /// Whether linking may go on.
  bool get sufficient;
}

/// Enough free space, or free space that is unknown (the check does not
/// refuse what it cannot measure).
final class FreeSpaceSufficient extends FreeSpaceCheck {
  const FreeSpaceSufficient({required this.neededBytes, this.availableBytes});

  final int neededBytes;

  /// Null when the device did not report its free space.
  final int? availableBytes;

  @override
  bool get sufficient => true;
}

/// Not enough free space: linking is refused and nothing is stored.
final class FreeSpaceShort extends FreeSpaceCheck {
  const FreeSpaceShort({
    required this.neededBytes,
    required this.availableBytes,
  });

  final int neededBytes;
  final int availableBytes;

  /// How many more bytes must be freed.
  int get missingBytes => neededBytes - availableBytes;

  @override
  bool get sufficient => false;
}

/// Compares [neededBytes] with [availableBytes] (null when unknown).
FreeSpaceCheck checkFreeSpace({
  required int neededBytes,
  required int? availableBytes,
}) {
  if (availableBytes == null || availableBytes >= neededBytes) {
    return FreeSpaceSufficient(
      neededBytes: neededBytes,
      availableBytes: availableBytes,
    );
  }
  return FreeSpaceShort(
    neededBytes: neededBytes,
    availableBytes: availableBytes,
  );
}
