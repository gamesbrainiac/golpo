/// Failing step definitions for the `library-import` domain features. Each
/// step throws until the task named by the scenario's `@wip` tag implements it.
library;

import 'registry.dart';

void _pending(StepRegistry registry, Pattern pattern, String text) {
  registry.define(pattern, (ctx, args) {
    throw UnimplementedError(text);
  });
}

/// Registers the steps of `features/library-import` tagged `@domain`.
void registerLibraryImportSteps(StepRegistry registry) {
  // Watched folder.
  for (final text in [
    'the app is not running',
    'the app launches',
    'the app is running in the foreground',
    'the watcher checks the folder',
    'the app launches again',
    'the platform is Android',
    'no watched folder has been chosen',
    'no folder is scanned',
    'no error is reported',
  ]) {
    _pending(registry, text, text);
  }
  _pending(
    registry,
    'the file {string} is copied into the watched folder',
    'the file {string} is copied into the watched folder',
  );
  _pending(
    registry,
    'a book titled {string} appears in the library',
    'a book titled {string} appears in the library',
  );
  _pending(
    registry,
    'the file {string} appears in the watched folder',
    'the file {string} appears in the watched folder',
  );
  _pending(
    registry,
    'a book titled {string} appears in the library within {int} seconds',
    'a book titled {string} appears in the library within {int} seconds',
  );
  _pending(
    registry,
    'the file {string} in the watched folder is still growing',
    'the file {string} in the watched folder is still growing',
  );
  _pending(
    registry,
    'the file {string} is not imported yet',
    'the file {string} is not imported yet',
  );
  _pending(
    registry,
    'the file {string} stops growing',
    'the file {string} stops growing',
  );
  _pending(
    registry,
    'the file {string} in the watched folder was imported',
    'the file {string} in the watched folder was imported',
  );
  _pending(
    registry,
    'the file {string} is no longer in the watched folder or its content '
        'hash is remembered',
    'the file {string} is no longer in the watched folder or its content '
        'hash is remembered',
  );
  _pending(
    registry,
    'the library holds {int} book',
    'the library holds {int} book',
  );

  // Folder import.
  _pending(
    registry,
    RegExp(r'^a folder with the files (.+)$'),
    'a folder with the files <list>',
  );
  _pending(registry, 'the folder is imported', 'the folder is imported');
  _pending(
    registry,
    RegExp(r'^the book plays the parts in the order (.+)$'),
    'the book plays the parts in the order <list>',
  );
  _pending(registry, 'the book has {int} parts', 'the book has {int} parts');
  _pending(
    registry,
    'the book cover is {string}',
    'the book cover is {string}',
  );
  _pending(registry, 'no book is created', 'no book is created');
  _pending(
    registry,
    'the import reports that no audio was found',
    'the import reports that no audio was found',
  );
  _pending(
    registry,
    'a folder with the subfolders {string} and {string} that each hold audio '
        'files',
    'a folder with the subfolders {string} and {string} that each hold audio '
        'files',
  );
  _pending(
    registry,
    'a library folder is created',
    'a library folder is created',
  );
  _pending(
    registry,
    'the library folder holds {int} books',
    'the library folder holds {int} books',
  );

  // Zip import.
  _pending(
    registry,
    'a zip archive with {int} mp3 files',
    'a zip archive with {int} mp3 files',
  );
  _pending(
    registry,
    'a zip archive with {int} mp3 files and an entry whose path escapes the '
        'extraction directory',
    'a zip archive with {int} mp3 files and an entry whose path escapes the '
        'extraction directory',
  );
  _pending(
    registry,
    'the zip archive is imported',
    'the zip archive is imported',
  );
  _pending(registry, '{int} book is added', '{int} book is added');
  _pending(
    registry,
    'the import reports that {int} entry was skipped',
    'the import reports that {int} entry was skipped',
  );
  _pending(
    registry,
    'a zip archive that cannot be read',
    'a zip archive that cannot be read',
  );
  _pending(registry, 'no book is added', 'no book is added');
  _pending(
    registry,
    'no partial extracted files remain',
    'no partial extracted files remain',
  );
  _pending(
    registry,
    'the import reports the file name with the reason {string}',
    'the import reports the file name with the reason {string}',
  );
  _pending(
    registry,
    'a zip archive that extracts to {int} GB',
    'a zip archive that extracts to {int} GB',
  );
  _pending(
    registry,
    'the free space is {int} GB',
    'the free space is {int} GB',
  );
  _pending(registry, 'extraction does not start', 'extraction does not start');
  _pending(
    registry,
    'the import reports that {int} GB more space is needed',
    'the import reports that {int} GB more space is needed',
  );
}
