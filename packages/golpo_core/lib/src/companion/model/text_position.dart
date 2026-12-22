/// A place in a converted text (add-companion-texts design D7).
library;

import 'text_model.dart';

/// Chapter index, top-level block index and character offset into that
/// block's [TextBlock.plainText]: the three columns of
/// `text_reading_positions`. Positions order by chapter, then block, then
/// offset.
final class TextLocation implements Comparable<TextLocation> {
  const TextLocation({
    required this.chapterIndex,
    this.blockIndex = 0,
    this.charOffset = 0,
  }) : assert(chapterIndex >= 0 && blockIndex >= 0 && charOffset >= 0);

  /// The start of the text.
  static const start = TextLocation(chapterIndex: 0);

  /// Zero-based index in the chapter list.
  final int chapterIndex;

  /// Zero-based top-level block of the chapter.
  final int blockIndex;

  /// Characters into the block's plain text.
  final int charOffset;

  @override
  int compareTo(TextLocation other) {
    final c = chapterIndex.compareTo(other.chapterIndex);
    if (c != 0) return c;
    final b = blockIndex.compareTo(other.blockIndex);
    if (b != 0) return b;
    return charOffset.compareTo(other.charOffset);
  }

  bool operator <(TextLocation other) => compareTo(other) < 0;
  bool operator <=(TextLocation other) => compareTo(other) <= 0;
  bool operator >(TextLocation other) => compareTo(other) > 0;
  bool operator >=(TextLocation other) => compareTo(other) >= 0;

  /// This position moved onto an existing place of [manifest]: the chapter
  /// is limited to the last one, the block to the last block of that
  /// chapter. When the chapter or block had to move, the offset becomes 0;
  /// otherwise it is kept (see [clampedInChapter] to limit it to the block's
  /// length). A text with no chapters gives [start].
  TextLocation clampedTo(TextManifest manifest) {
    if (manifest.chapters.isEmpty) return start;
    final last = manifest.chapters.length - 1;
    if (chapterIndex > last) {
      return TextLocation(
        chapterIndex: last,
        blockIndex: _lastBlock(manifest.chapters[last].blockCount),
      );
    }
    final lastBlock = _lastBlock(manifest.chapters[chapterIndex].blockCount);
    if (blockIndex > lastBlock) {
      return TextLocation(chapterIndex: chapterIndex, blockIndex: lastBlock);
    }
    return this;
  }

  /// This position with the offset limited to the length of its block in
  /// [chapter] (which must be the chapter at [chapterIndex]). A block index
  /// past the end becomes the start of the last block.
  TextLocation clampedInChapter(TextChapter chapter) {
    if (chapter.blocks.isEmpty) {
      return TextLocation(chapterIndex: chapterIndex);
    }
    final last = chapter.blocks.length - 1;
    if (blockIndex > last) {
      return TextLocation(chapterIndex: chapterIndex, blockIndex: last);
    }
    final length = chapter.blocks[blockIndex].plainText.length;
    if (charOffset <= length) return this;
    return TextLocation(
      chapterIndex: chapterIndex,
      blockIndex: blockIndex,
      charOffset: length,
    );
  }

  static int _lastBlock(int blockCount) => blockCount == 0 ? 0 : blockCount - 1;

  @override
  bool operator ==(Object other) =>
      other is TextLocation &&
      other.chapterIndex == chapterIndex &&
      other.blockIndex == blockIndex &&
      other.charOffset == charOffset;

  @override
  int get hashCode => Object.hash(chapterIndex, blockIndex, charOffset);

  @override
  String toString() => 'TextLocation($chapterIndex:$blockIndex+$charOffset)';
}
