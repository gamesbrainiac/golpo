/// The words of a sentence or a block, numbered as a map numbers them.
///
/// A map counts the words of the WHOLE text, 1-based: every chapter in order,
/// each word as [WordIndex] counts it. Front and back matter is included,
/// because narrators do read forewords; only what the index leaves out (a
/// licence inside a chapter, pictures) has no number.
library;

import '../matching/matter.dart';
import '../model/text_model.dart';
import '../position/body_word_space.dart';
import '../position/word_index.dart';
import '../position/word_place.dart';

/// Words [first] to [last] of a text, both included, 1-based.
typedef WordRange = ({int first, int last});

/// The word space of a map over [index]: [BodyWordSpace.locateWord] leads from
/// a word of the map to its chapter and block, and
/// `startOfBlock(flatBlock(chapter, block)) + n` is the map's number of word
/// `n` (1-based) of a block.
///
/// Unlike [WordIndex.bodySpace] it counts front and back matter too. Derive it
/// once and keep it.
BodyWordSpace mapWordSpace(WordIndex index) => BodyWordSpace(
  WordIndex(
    converterVersion: index.converterVersion,
    chapters: [
      for (final c in index.chapters)
        ChapterWordIndex(
          id: c.id,
          totalWords: c.totalWords,
          matter: MatterPlacement.body,
          blockStarts: c.blockStarts,
        ),
    ],
  ),
);

/// The words of the block that holds [word], or null when there is none.
WordRange? blockWordsAt(BodyWordSpace space, int word) {
  final flat = space.blockOfWord(word);
  if (flat == null) return null;
  final before = space.startOfBlock(flat);
  return (first: before + 1, last: before + space.wordsInBlock(flat));
}

/// The words of the sentence of [block] that holds [word], where
/// [wordsBefore] words of the map come before the block
/// (`space.startOfBlock`). Null when [word] is not in the block.
///
/// The sentence is the one that [placeOfWord] points at.
WordRange? sentenceWordsAt(TextBlock block, int wordsBefore, int word) {
  final sentence = placeOfWord(block, word - wordsBefore)?.sentence;
  if (sentence == null) return null;
  final text = block.plainText;
  final before = wordsBefore + countWords(text.substring(0, sentence.start));
  final last =
      before + countWords(text.substring(sentence.start, sentence.end));
  // Parts of words without spaces (Thai) are rounded: [word] stays inside.
  return (
    first: before + 1 < word ? before + 1 : word,
    last: last > word ? last : word,
  );
}
