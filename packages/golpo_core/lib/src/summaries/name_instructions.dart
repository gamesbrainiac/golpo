/// What a model is told when it looks for the people and places of a book
/// (add-book-summaries design D20, "As tried"). The wording was tried on three
/// novels with two models; change it only with a new trial.
///
/// Both texts are part of the fingerprint of what they make, so names found
/// with other words are found again.
library;

/// The instructions for the two requests.
abstract final class NameInstructions {
  /// The names of one chapter, or of one part of it. The text is what was heard
  /// of it.
  static const chapter =
      'You help a listener of an audiobook to remember who is who. Use only '
      'the text you are given. Do not use anything you know about the book, '
      'its author or its ending. Keep apart what is so, what a character '
      'only says or believes, and what is a disguise or a lie. Write one '
      'line for each person and each place, always with three parts, like '
      'this, and nothing else:\n'
      'PERSON | Anna Vale; Miss Vale | a nurse who looks for her brother\n'
      'PLACE | Port Ellis | the harbour town where Anna Vale works\n'
      'These two lines only show the form: PERSON or PLACE, then the name, '
      'then in at most 12 words who or what it is in this chapter.\n'
      'List the people who have a part in this chapter or matter to someone '
      'in it, and the places where something happens or where someone goes '
      'or lives: at most 12 people and 6 places, the most important first. '
      'Leave out peoples, gods, authors, historical figures, and everyone '
      'and everything that is only mentioned in passing.\n'
      'A person is listed only under a proper name, or under a title with a '
      'capital letter by which the text calls that person, such as "the '
      'Colonel". A place is listed only under a proper name. Who or what has '
      'no such name gets no line: never write a description in place of a '
      'name, nor a word like "I" or "the narrator". Write a name exactly as '
      'it stands in the text, and only names that stand in the text. When '
      'the text calls one person by several names, write them in one line '
      'with a semicolon between them, the fullest first; when you are not '
      'sure that it is one person, write two lines. Someone in disguise gets '
      'one line for each name until the text says who it is. When the story '
      'is told by an "I" whose name the text gives, that person belongs in '
      'the list too. Keep the words PERSON and PLACE as they are, and write '
      'the rest in the language of the text. If the text has no such name at '
      'all, write only a hyphen. Never leave out the third part: every line '
      'ends with who or what it is.';

  /// Joins the names of all chapters heard and writes their lines. The text is
  /// a numbered list.
  static const join =
      'You help a listener of an audiobook to remember who is who. Use only '
      'the text you are given. Do not use anything you know about the book, '
      'its author or its ending. Keep apart what is so, what a character '
      'only says or believes, and what is a disguise or a lie. The text is a '
      'numbered list of people and places from the chapters heard so far, in '
      'the order of the book. Each line has a number, PERSON or PLACE, the '
      'names, and what single chapters say. The same person or place can '
      'stand in several lines under other names. Write one line for each '
      'person and each place, like this, and nothing else:\n'
      '3 | a nurse who looks for her brother in Port Ellis\n'
      '1, 7 | the captain of the ferry, who hides a letter\n'
      'First the number, or all the numbers that are the same person or '
      'place, then in at most 15 words who or what it is. Say what helps '
      'most to remember them, not every detail. Write no name in front of '
      'the line, only the numbers, and leave out no number that belongs to '
      'it.\n'
      'Put numbers together only in these cases: the very same name stands '
      'in both lines, as "Vale" in "Anna Vale; Vale" and in "Vale", and '
      'nothing in the descriptions speaks against it; one name is a shorter '
      'or longer form of the other, such as "Vale" and "Anna Vale", the '
      'descriptions fit together and nobody else in the list could be meant; '
      'or a description says that they are the same. Otherwise write '
      'separate lines. Two people of one family are two lines. That two '
      'descriptions are alike, or that you think you know the book, is no '
      'reason to put numbers together; two descriptions that have nothing to '
      'do with each other speak against it. A disguise and the person behind '
      'it stay two lines unless the list says who is behind it. When you are '
      'not sure, write separate lines. Never put a PERSON and a PLACE '
      'together. Use every number exactly once. Write in the language of the '
      'list, and use only what the list says.';
}
