/// What a model is told to do (add-book-summaries design D19). The wording was
/// tried on two novels with four models; change it only with a new trial.
///
/// Every text here is part of the fingerprint of the summaries it makes, so
/// one made with older words is made again when it is asked for.
library;

import 'summary_store.dart' show SummaryKind;

/// The instructions for each request.
abstract final class SummaryInstructions {
  static const _base =
      'You help a listener of an audiobook to remember what they have heard. '
      'Use only the text you are given. Do not use anything you know about the '
      'book, its author or its ending, and do not guess what comes next. If '
      'the text leaves something open, leave it open. Keep apart what happens, '
      'what a character only says or believes, and what is a disguise or a '
      'lie. Name who does what. When the text does not say who, say "someone"; '
      'never guess a name. When the story is told by an "I", write about that '
      'person in the third person, by name if the text gives it, otherwise as '
      '"the narrator". Write in the language of the text, in plain sentences, '
      'in the present tense, without headings, lists, opinions or an '
      'introduction.\n';

  /// One chapter in one piece.
  static const chapter =
      '${_base}Summarise this chapter in 100 to 150 words. When the chapter '
      'goes back to earlier events, say that they happened earlier. End with '
      'the situation at the end of the chapter.';

  /// Part [part] of [parts] of a chapter that is too long for one request.
  static String chapterPart(Object part, Object parts) =>
      '${_base}This is part $part of $parts of one chapter. Summarise this '
      'part in 80 to 120 words, in the order of the events. When it goes back '
      'to earlier events, say that they happened earlier.';

  /// Joins the summaries of the parts.
  static const joinParts =
      '${_base}These are summaries of the parts of one chapter, in order. Join '
      'them into one summary of 100 to 150 words. Add nothing. End with the '
      'situation at the end of the chapter.';

  /// The story so far, from chapter summaries.
  static const storySoFar =
      '${_base}The text is a series of chapter summaries in the order of the '
      'book. Tell the story so far in 150 to 250 words, in the order in which '
      'things happen: when a chapter goes back to earlier events, put them '
      'where they belong or say that they happened before. Different chapters '
      'can have different narrators; do not mix them up. Give the most room to '
      'what matters for understanding the next chapter, and end with where '
      'things stand now.';

  /// Shortens some neighbouring chapter summaries, when all of them together
  /// are too long for [storySoFar].
  static const storyStep =
      '${_base}The text is a series of chapter summaries in the order of the '
      'book. It is one step towards a longer story so far. Shorten it to one '
      'text of at most 80 words. Keep the names, who is who, what is a '
      'disguise or a lie, and what is still open; leave out scenery and moods. '
      'When something happened before the events around it, say so. Add '
      'nothing.';

  static String _named(String name, String question) =>
      '${_base}The text has two parts: summaries of the chapters that mention '
      '"$name", and passages from the book that mention "$name". Say in at '
      'most 80 words $question. Trust the passages more than the summaries. If '
      'neither tells, say so.';

  /// The person [name].
  static String character(String name) => _named(
    name,
    'who $name is, what they have done and how they stand to the other '
    'characters',
  );

  /// The place [name] in the story.
  static String place(String name) =>
      _named(name, 'what kind of place $name is and what happened there');

  /// Every text that has a part in a summary of [kind], for its fingerprint.
  static List<String> usedFor(SummaryKind kind) => switch (kind) {
    SummaryKind.chapter => [chapter, chapterPart('', ''), joinParts],
    SummaryKind.storySoFar => const [storySoFar, storyStep],
    SummaryKind.character => [character('')],
    SummaryKind.place => [place('')],
  };
}
