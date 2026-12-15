/// Failing step definitions for the link-in-place scenarios (owner decision
/// of 2026-12-15, add-library design L1 to L11) across `library-import`,
/// `library-organization` and `library-persistence`. Each step throws until
/// the task named by the scenario's `@wip` tag implements it.
library;

import 'registry.dart';

void _pending(StepRegistry registry, String pattern) {
  registry.define(pattern, (ctx, args) {
    throw UnimplementedError(pattern);
  });
}

/// Registers the pending link-in-place steps.
void registerLibraryLinkSteps(StepRegistry registry) {
  const patterns = [
    'the picker returns the linked document {string}',
    'the linked documents are imported',
    'a book titled {string} is added whose file is the document {string}',
    'no audio is written to Golpo\'s storage',
    'the library is reopened',
    'Golpo holds read access to the document {string}',
    'the book {string} is still linked to the document {string}',
    'the library holds a book linked to the document {string}',
    'the book {string} is opened for playback',
    'the player receives the document reference of {string}',
    'the picker returns a linked 1 GB m4b with title, author, cover and chapters',
    'the book\'s title, author, cover, chapters and content hash are stored',
    'less than {int} MB of the document is read',
    'a 1 GB m4b on the Galaxy Tab S8',
    'the user picks it with {string}',
    'the book is in the library within {int} seconds of the picker closing',
    'a batch of {int} linked documents is importing',
    'the access taken for the cancelled documents is released',
    'the picker returns the cloud document {string} that cannot be read in place',
    'a book titled {string} is added whose audio is a copy in Golpo\'s storage',
    'the summary says {string} was copied',
    'Golpo holds as many file grants as the platform keeps, less the reserved headroom',
    'the summary suggests adding the folder of {string} instead',
    'every earlier linked book still has access to its file',
    'the folder picker returns a linked folder with the files {string}, {string} and {string}',
    'the linked folder is imported',
    'the book has {int} parts read from the linked folder',
    'Golpo holds {int} access grant for the folder',
    'the library holds a book linked to the document {string} at 10:00',
    'the picker returns the linked document {string} with the same content',
    'the linked documents are imported and the user chooses replace',
    'the book links the document {string} at 10:00 in the same folder',
    'the access to {string} is released',
    'the document {string} still exists',
    'the library holds the book {string} linked to the document {string} with progress and a bookmark',
    'the library folder {string} holds the copied book {string} and the book {string} linked to the document {string}',
    'the user deletes the folder {string} and confirms',
    'the audio file of {string} is removed from the device',
    'the library holds the copied book {string} of {int} bytes and the linked book {string} of {int} bytes',
    '{string} is listed as stored in your files',
    'the space Golpo uses is shown as {string}',
    'a book linked to the document {string} is saved',
    'its part stores the document reference, the covering grant, the display name, the size and the modified time',
    'its part stores no absolute path',
    'a library database from the schema version before linked files with books, parts, chapters and positions',
    'the library is opened with linked files',
    'the schema is migrated and every book, part, chapter and position is intact',
    'every part is recorded as copied',
    'the document {string} is moved or deleted outside Golpo',
    'the book {string} is flagged missing',
    'the book {string} keeps its position 10:00',
    'Golpo\'s access to the document {string} is removed',
    'the opening fails as missing files',
    'the user exports the library data',
    'the backup holds the document reference, display name, size and content hash of {string}',
    'the backup holds no audio',
    'a backup holds a book linked to the document {string}',
    'Golpo holds access to the document {string} with the same size and content',
    'the user imports the backup',
    'the book {string} is linked to the document {string} again',
    'Golpo holds no access to the document {string}',
    'the book {string} is restored as {string} with progress kept',
  ];
  for (final pattern in patterns) {
    _pending(registry, pattern);
  }
}
