/// Bounds applied to everything a plugin returns (task 4.2).
///
/// The spec fixes only a few of these (10 metadata candidates, non-negative
/// integer sizes, `confidence` in 0..1); the rest are this task's choices,
/// kept here in one place so the SDK's `policy/limits.json` can mirror them.
/// Lengths count Unicode code points after sanitising, see
/// `sanitizeDisplayText`.
abstract final class ContractLimits {
  /// Integers must survive a round trip through JSON doubles (2^53 - 1).
  static const maxSafeInteger = 9007199254740991;

  /// Most items kept from one `search` page; later items are dropped.
  static const maxSearchItems = 100;

  /// Most candidates kept from `lookupMetadata` (spec: 10).
  static const maxMetadataCandidates = 10;

  /// Most entries kept from one `pullProgress` result.
  static const maxProgressEntries = 1000;

  /// Most chapters in one details result.
  static const maxChapters = 1000;

  /// Most authors, and most narrators, per item.
  static const maxPeople = 20;

  /// Most acquire methods read (only `free` and `credit` are kept anyway).
  static const maxAcquireMethods = 16;

  /// Ids (items, books) are opaque but must be usable as keys.
  static const idMaxLength = 256;

  /// Opaque page token.
  static const pageTokenMaxLength = 512;

  static const titleMaxLength = 300;
  static const personNameMaxLength = 200;
  static const descriptionMaxLength = 10000;
  static const publisherMaxLength = 200;
  static const seriesNameMaxLength = 200;
  static const chapterTitleMaxLength = 300;
  static const displayNameMaxLength = 200;
  static const languageMaxLength = 35;

  /// Raw strings longer than this many UTF-16 units per allowed code point
  /// are refused without being scanned.
  static const rawLengthFactor = 8;

  static const urlMaxLength = 2048;

  /// Longest duration or position accepted: one year.
  static const maxDurationSeconds = 31536000;

  /// Series positions are `0..maxSeriesPosition`.
  static const maxSeriesPosition = 100000;

  /// A `{ credits: n }` availability is `1..maxCredits`.
  static const maxCredits = 1000;

  /// Earliest and latest year of a release date or timestamp.
  static const minYear = 1000;
  static const maxYear = 2999;

  /// An `updatedAt` further ahead of the host clock than this is refused,
  /// so a plugin cannot win every latest-wins conflict by lying.
  static const maxClockSkew = Duration(days: 1);

  /// Issues recorded per result; further ones are only counted.
  static const maxReportedIssues = 100;
}
