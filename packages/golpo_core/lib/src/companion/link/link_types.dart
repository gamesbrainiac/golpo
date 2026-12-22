/// Core values of a companion text link (add-companion-texts design D1,
/// D16). Pure, immutable, equal by value; the Drift rows are
/// `CompanionTexts`, `TextChapterMatches`, `TextReadingPositions` and
/// `TextCorrectionPoints` in `library/db/tables.dart`.
library;

import '../../plugins/contracts/text_item.dart' show TextFormat;

/// Where a text came from; [name] is the stored column value.
enum TextSourceKind {
  /// A file the user picked on the device.
  device,

  /// A text downloaded through a plugin.
  plugin;

  /// The kind stored as [value], or null when unknown.
  static TextSourceKind? tryParse(String value) {
    for (final k in values) {
      if (k.name == value) return k;
    }
    return null;
  }
}

/// Who made a chapter match; [name] is the stored column value.
enum MatchOrigin {
  /// Computed by the matcher.
  auto,

  /// Chosen by the user.
  manual;

  /// The origin stored as [value], or null when unknown.
  static MatchOrigin? tryParse(String value) {
    for (final o in values) {
      if (o.name == value) return o;
    }
    return null;
  }
}

/// The fix a linked text with a missing file offers (a restored backup holds
/// the row, never the bytes): plugin texts download again, device files are
/// added again.
enum MissingFileAction {
  /// A plugin text: download it again through the plugin.
  downloadAgain('Download again'),

  /// A device file: pick the file again.
  addFileAgain('Add the file again');

  const MissingFileAction(this.label);

  /// The card's action label.
  final String label;

  /// The action for a text from [source].
  static MissingFileAction forSource(TextSourceKind source) =>
      source == TextSourceKind.plugin ? downloadAgain : addFileAgain;
}

/// A stored companion text and its link to an audiobook. A null [bookId]
/// is an unlinked text. A book has at most one linked text.
final class CompanionTextLink {
  /// A text row.
  const CompanionTextLink({
    required this.id,
    required this.bookId,
    required this.format,
    required this.title,
    required this.authors,
    required this.language,
    required this.sourceKind,
    required this.pluginId,
    required this.pluginItemId,
    required this.size,
    required this.sha256,
    required this.convertedVersion,
    required this.wholeBookEstimate,
    required this.importedAt,
  });

  /// UUID; names the text's directory.
  final String id;

  /// The linked audiobook, or null when unlinked.
  final String? bookId;

  /// File format (the plugin contract's [TextFormat]; stored by `wireName`).
  final TextFormat format;

  /// Display title.
  final String title;

  /// Display authors; empty when unknown.
  final String authors;

  /// Language tag, if known.
  final String? language;

  /// Where the text came from.
  final TextSourceKind sourceKind;

  /// The supplying plugin, for plugin texts.
  final String? pluginId;

  /// The text's id at the plugin, for plugin texts.
  final String? pluginItemId;

  /// Size of the stored original in bytes.
  final int size;

  /// SHA-256 of the stored original, lower-case hex.
  final String sha256;

  /// Version of the converter that built the cache.
  final int convertedVersion;

  /// Whether the whole-book proportional estimate is on for this book.
  final bool wholeBookEstimate;

  /// When the text entered Golpo.
  final DateTime importedAt;

  /// Whether the text is linked to an audiobook.
  bool get isLinked => bookId != null;

  @override
  bool operator ==(Object other) =>
      other is CompanionTextLink &&
      other.id == id &&
      other.bookId == bookId &&
      other.format == format &&
      other.title == title &&
      other.authors == authors &&
      other.language == language &&
      other.sourceKind == sourceKind &&
      other.pluginId == pluginId &&
      other.pluginItemId == pluginItemId &&
      other.size == size &&
      other.sha256 == sha256 &&
      other.convertedVersion == convertedVersion &&
      other.wholeBookEstimate == wholeBookEstimate &&
      other.importedAt == importedAt;

  @override
  int get hashCode => Object.hash(
    id,
    bookId,
    format,
    title,
    authors,
    language,
    sourceKind,
    pluginId,
    pluginItemId,
    size,
    sha256,
    convertedVersion,
    wholeBookEstimate,
    importedAt,
  );

  @override
  String toString() =>
      'CompanionTextLink($id, book: $bookId, ${format.wireName})';
}

/// Pairs an audio chapter with a text chapter.
final class ChapterMatch {
  /// A match; [confidence] is from 0 to 1.
  const ChapterMatch({
    required this.bookId,
    required this.audioChapterIndex,
    required this.textChapterIndex,
    required this.origin,
    required this.confidence,
  });

  /// The audiobook.
  final String bookId;

  /// Zero-based audio chapter.
  final int audioChapterIndex;

  /// Zero-based text chapter; null when the audio chapter has no text.
  final int? textChapterIndex;

  /// Who made the match.
  final MatchOrigin origin;

  /// Confidence from 0 to 1.
  final double confidence;

  @override
  bool operator ==(Object other) =>
      other is ChapterMatch &&
      other.bookId == bookId &&
      other.audioChapterIndex == audioChapterIndex &&
      other.textChapterIndex == textChapterIndex &&
      other.origin == origin &&
      other.confidence == confidence;

  @override
  int get hashCode => Object.hash(
    bookId,
    audioChapterIndex,
    textChapterIndex,
    origin,
    confidence,
  );

  @override
  String toString() =>
      'ChapterMatch($bookId, audio $audioChapterIndex -> '
      '$textChapterIndex, ${origin.name}, $confidence)';
}

/// Where the user stopped reading a book's text.
final class TextReadingPosition {
  /// A saved position.
  const TextReadingPosition({
    required this.bookId,
    required this.textChapter,
    required this.blockIndex,
    required this.charOffset,
    required this.updatedAt,
  });

  /// The audiobook.
  final String bookId;

  /// Zero-based text chapter.
  final int textChapter;

  /// Zero-based block in the chapter.
  final int blockIndex;

  /// Character offset in the block.
  final int charOffset;

  /// When it was saved.
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is TextReadingPosition &&
      other.bookId == bookId &&
      other.textChapter == textChapter &&
      other.blockIndex == blockIndex &&
      other.charOffset == charOffset &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(bookId, textChapter, blockIndex, charOffset, updatedAt);

  @override
  String toString() =>
      'TextReadingPosition($bookId, chapter $textChapter, block $blockIndex, '
      'offset $charOffset)';
}

/// A user correction tying an audio time in a chapter to a word.
final class TextCorrectionPoint {
  /// A correction point.
  const TextCorrectionPoint({
    required this.bookId,
    required this.audioChapterId,
    required this.audioMs,
    required this.textBlock,
    required this.wordOffset,
    required this.createdAt,
  });

  /// The audiobook.
  final String bookId;

  /// The audio chapter's id.
  final String audioChapterId;

  /// Audio position inside the chapter, in milliseconds.
  final int audioMs;

  /// Zero-based text block.
  final int textBlock;

  /// Word offset inside the chapter.
  final int wordOffset;

  /// When it was made.
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is TextCorrectionPoint &&
      other.bookId == bookId &&
      other.audioChapterId == audioChapterId &&
      other.audioMs == audioMs &&
      other.textBlock == textBlock &&
      other.wordOffset == wordOffset &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    bookId,
    audioChapterId,
    audioMs,
    textBlock,
    wordOffset,
    createdAt,
  );

  @override
  String toString() =>
      'TextCorrectionPoint($bookId, $audioChapterId, ${audioMs}ms -> '
      'word $wordOffset)';
}
