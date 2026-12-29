import '../strict_manifest_reader.dart' as strict;

/// Bounds applied to everything a plugin returns (task 4.2).
///
/// The spec fixes only a few of these (10 metadata candidates, non-negative
/// integer sizes, `confidence` in 0..1); the rest are this task's choices,
/// kept here in one place so the SDK's `policy/limits.json` can mirror them.
/// Lengths count Unicode code points after sanitising, see
/// `sanitizeDisplayText`.
abstract final class ContractLimits {
  /// Integers must survive a round trip through JSON doubles (2^53 - 1).
  static const maxSafeInteger = strict.maxSafeInteger;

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

  /// Most `tags` kept of one item (SRD-424).
  static const maxItemTags = 3;

  /// Longest tag of an item. A longer one is dropped, not cut.
  static const itemTagMaxLength = 16;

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

  /// Longest timestamp text (`expiresAt`, `updatedAt`) looked at.
  static const timestampMaxLength = 40;

  /// Longest base64 text of a content key, IV or tag looked at: a 32 byte key
  /// needs 44 characters.
  static const maxBase64Chars = 64;

  /// Most files in one download descriptor (one per chapter at most
  /// [maxChapters]); more rejects the descriptor.
  static const maxDownloadFiles = 1000;

  /// Largest `sizeBytes` of one file, and of all files of one descriptor
  /// together: 64 GiB. The spec sets no audio ceiling (texts have their own
  /// 100 MB one); this bounds the sum far below integer overflow.
  static const maxDownloadBytes = 68719476736;

  /// Most request headers one descriptor file may ask the host to send.
  static const maxDownloadHeaders = 16;

  /// Longest request header name, and value, a descriptor file may carry
  /// (ASCII characters).
  static const downloadHeaderNameMaxLength = 64;
  static const downloadHeaderValueMaxLength = 4096;

  /// Longest `mimeType` (`type/subtype`, RFC 6838 allows 127 per part).
  static const mimeTypeMaxLength = 255;

  /// A descriptor whose `expiresAt` is this close (or past) must be
  /// refreshed with `getDownload` before a transfer starts (spec: 60 s).
  static const descriptorRefreshMargin = Duration(seconds: 60);

  /// Most items kept from one `searchTexts` page; later ones are dropped.
  static const maxTextSearchItems = 100;

  /// Most `formats` entries of one text item that are looked at; later ones
  /// are reported as one `too-many` truncation (the format set has three
  /// members, so more can only be repeats or junk).
  static const maxTextFormatEntries = 16;

  /// Longest `label` of a text format entry.
  static const textFormatLabelMaxLength = 100;

  /// Largest `sizeBytes` of a text file: 100 MB, taken as 100 MiB
  /// (100 * 1024 * 1024); the spec does not say which megabyte.
  static const maxTextDownloadBytes = 104857600;
}
