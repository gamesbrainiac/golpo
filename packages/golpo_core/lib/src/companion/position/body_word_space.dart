/// The text body as one word space, for the whole-book estimate (add-companion-
/// texts task 3.19, design D16 "Books without chapters").
///
/// A one-file audiobook without chapters is one audio chapter spanning the text
/// body: every text chapter that is not front or back matter, in order. The
/// words of the body are numbered 1 to [WordIndex.bodyWords] across chapters,
/// and the blocks of ALL chapters (matter chapters included, with zero counted
/// words) are numbered by one flat index, so [PositionMap] runs over this
/// space unchanged.
///
/// Derived from a [WordIndex] at load time (two prefix arrays); the
/// `words.json` format does not change.
library;

import 'dart:typed_data';

import '../matching/matter.dart';
import 'word_index.dart';

/// A text chapter and a block of it.
typedef TextBlockRef = ({int chapter, int block});

/// The body of [index] as a [BlockWordSpace].
final class BodyWordSpace implements BlockWordSpace {
  /// The body space of [index]. O(chapters) to build.
  BodyWordSpace(this.index)
    : _bodyBefore = Int64List(index.chapters.length + 1),
      _flatBefore = Int64List(index.chapters.length + 1) {
    for (var c = 0; c < index.chapters.length; c++) {
      final chapter = index.chapters[c];
      _bodyBefore[c + 1] =
          _bodyBefore[c] +
          (chapter.matter == MatterPlacement.body ? chapter.totalWords : 0);
      _flatBefore[c + 1] = _flatBefore[c] + chapter.blockCount;
    }
  }

  /// The text.
  final WordIndex index;

  // Body words before chapter c (entry c) / through it (entry c + 1).
  final Int64List _bodyBefore;

  // Flat blocks before chapter c.
  final Int64List _flatBefore;

  @override
  int get totalWords => _bodyBefore[index.chapters.length];

  @override
  int get blockCount => _flatBefore[index.chapters.length];

  // The chapter holding flat block [flat] (0 <= flat < blockCount).
  int _chapterOfFlat(int flat) {
    var lo = 0;
    var hi = index.chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_flatBefore[mid] <= flat) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The flat block number of block [block] of chapter [chapter], or -1 when
  /// either is out of range.
  int flatBlock(int chapter, int block) {
    if (chapter < 0 || chapter >= index.chapters.length) return -1;
    if (block < 0 || block >= index.chapters[chapter].blockCount) return -1;
    return _flatBefore[chapter] + block;
  }

  /// The chapter and block of flat block [flat], or null when out of range.
  TextBlockRef? locate(int flat) {
    if (flat < 0 || flat >= blockCount) return null;
    final c = _chapterOfFlat(flat);
    return (chapter: c, block: flat - _flatBefore[c]);
  }

  @override
  int startOfBlock(int block) {
    final c = _chapterOfFlat(block);
    final chapter = index.chapters[c];
    final local = block - _flatBefore[c];
    return chapter.matter == MatterPlacement.body
        ? _bodyBefore[c] + chapter.startOfBlock(local)
        : _bodyBefore[c];
  }

  @override
  int wordsInBlock(int block) {
    final c = _chapterOfFlat(block);
    final chapter = index.chapters[c];
    return chapter.matter == MatterPlacement.body
        ? chapter.wordsInBlock(block - _flatBefore[c])
        : 0;
  }

  @override
  int? blockOfWord(int word) {
    if (word < 1 || word > totalWords) return null;
    // The first chapter whose cumulative body words reach [word]: a body
    // chapter with counted words.
    var lo = 0;
    var hi = index.chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_bodyBefore[mid + 1] >= word) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    final local = index.chapters[lo].blockOfWord(word - _bodyBefore[lo]);
    return local == null ? null : _flatBefore[lo] + local;
  }

  /// The chapter and block holding body word [word] (1-based), or null when
  /// outside `1..totalWords`. Binary search over the cumulative chapter totals.
  TextBlockRef? locateWord(int word) {
    final flat = blockOfWord(word);
    return flat == null ? null : locate(flat);
  }
}
