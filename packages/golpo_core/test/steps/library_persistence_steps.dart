/// Failing step definitions for the library-persistence domain features.
///
/// Every step throws until the task named by the scenario's `@LIB-1xx` tag
/// implements it.
library;

import 'registry.dart';

/// Registers the library-persistence steps.
void registerLibraryPersistenceSteps(StepRegistry registry) {
  registry.define('the bookmarks feature registered a backup section', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the bookmarks feature registered a backup section',
    );
  });
  registry.define('the user exports', (ctx, args) {
    throw UnimplementedError('the user exports');
  });
  registry.define(
    'the backup file contains that section beside the library data',
    (ctx, args) {
      throw UnimplementedError(
        'the backup file contains that section beside the library data',
      );
    },
  );
  registry.define('the library is empty', (ctx, args) {
    throw UnimplementedError('the library is empty');
  });
  registry.define('the export still succeeds with settings only', (ctx, args) {
    throw UnimplementedError('the export still succeeds with settings only');
  });
  registry.define('writing the backup fails for lack of space', (ctx, args) {
    throw UnimplementedError('writing the backup fails for lack of space');
  });
  registry.define('the user sees an error and no partial file is left', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the user sees an error and no partial file is left',
    );
  });
  registry.define('the user imports a backup and the audio files are present', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the user imports a backup and the audio files are present',
    );
  });
  registry.define(
    'folders, order, progress and settings are restored and books are linked to their files',
    (ctx, args) {
      throw UnimplementedError(
        'folders, order, progress and settings are restored and books are linked to their files',
      );
    },
  );
  registry.define('a backup entry has no matching audio file', (ctx, args) {
    throw UnimplementedError('a backup entry has no matching audio file');
  });
  registry.define('the entry is restored as {string} with progress kept', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the entry is restored as {string} with progress kept',
    );
  });
  registry.define('the chosen file is not a valid backup', (ctx, args) {
    throw UnimplementedError('the chosen file is not a valid backup');
  });
  registry.define(
    'nothing changes and the user sees that the file is not a Golpo backup',
    (ctx, args) {
      throw UnimplementedError(
        'nothing changes and the user sees that the file is not a Golpo backup',
      );
    },
  );
  registry.define('the backup was made by a newer format version', (ctx, args) {
    throw UnimplementedError('the backup was made by a newer format version');
  });
  registry.define('the import is refused with an update message', (ctx, args) {
    throw UnimplementedError('the import is refused with an update message');
  });
  registry.define(
    'a backup of the same format version holds a section this app does not know',
    (ctx, args) {
      throw UnimplementedError(
        'a backup of the same format version holds a section this app does not know',
      );
    },
  );
  registry.define('the user imports it', (ctx, args) {
    throw UnimplementedError('the user imports it');
  });
  registry.define(
    'the known data is restored, the unknown section is skipped and the user is told it was skipped',
    (ctx, args) {
      throw UnimplementedError(
        'the known data is restored, the unknown section is skipped and the user is told it was skipped',
      );
    },
  );
  registry.define('the library is saved, loaded, exported or restored', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the library is saved, loaded, exported or restored',
    );
  });
  registry.define('no network request is made', (ctx, args) {
    throw UnimplementedError('no network request is made');
  });
  registry.define('a feature registered a table at schema version {int}', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'a feature registered a table at schema version {int}',
    );
  });
  registry.define('a version {int} database is opened', (ctx, args) {
    throw UnimplementedError('a version {int} database is opened');
  });
  registry.define(
    'the table is created by the same migration run and a failure restores the original database',
    (ctx, args) {
      throw UnimplementedError(
        'the table is created by the same migration run and a failure restores the original database',
      );
    },
  );
  registry.define('a feature table holds rows for a book', (ctx, args) {
    throw UnimplementedError('a feature table holds rows for a book');
  });
  registry.define('the book is deleted', (ctx, args) {
    throw UnimplementedError('the book is deleted');
  });
  registry.define('those rows no longer exist', (ctx, args) {
    throw UnimplementedError('those rows no longer exist');
  });
  registry.define(
    'books were imported when the app container had one absolute path',
    (ctx, args) {
      throw UnimplementedError(
        'books were imported when the app container had one absolute path',
      );
    },
  );
  registry.define('the app launches after an update that changes that path', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the app launches after an update that changes that path',
    );
  });
  registry.define('all books still resolve to their files', (ctx, args) {
    throw UnimplementedError('all books still resolve to their files');
  });
  registry.define('a stored relative path contains {string}', (ctx, args) {
    throw UnimplementedError('a stored relative path contains {string}');
  });
  registry.define('it is rejected and treated as a missing file', (ctx, args) {
    throw UnimplementedError('it is rejected and treated as a missing file');
  });
  registry.define('a library of {int} books', (ctx, args) {
    throw UnimplementedError('a library of {int} books');
  });
  registry.define('the Library tab is opened', (ctx, args) {
    throw UnimplementedError('the Library tab is opened');
  });
  registry.define(
    'the first screen of rows is shown within one second and scrolling is smooth',
    (ctx, args) {
      throw UnimplementedError(
        'the first screen of rows is shown within one second and scrolling is smooth',
      );
    },
  );
  registry.define('the user searches in a library of {int} books', (ctx, args) {
    throw UnimplementedError('the user searches in a library of {int} books');
  });
  registry.define('results update without blocking typing', (ctx, args) {
    throw UnimplementedError('results update without blocking typing');
  });
  registry.define('a library with nested folders and edited titles', (
    ctx,
    args,
  ) {
    throw UnimplementedError('a library with nested folders and edited titles');
  });
  registry.define('the app is force-quit and relaunched', (ctx, args) {
    throw UnimplementedError('the app is force-quit and relaunched');
  });
  registry.define('the same structure, titles and order are shown', (
    ctx,
    args,
  ) {
    throw UnimplementedError('the same structure, titles and order are shown');
  });
  registry.define('the app is killed while a library change is being saved', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the app is killed while a library change is being saved',
    );
  });
  registry.define(
    'on relaunch the library reflects either the whole change or none of it',
    (ctx, args) {
      throw UnimplementedError(
        'on relaunch the library reflects either the whole change or none of it',
      );
    },
  );
  registry.define('one part of a multi-file book is missing', (ctx, args) {
    throw UnimplementedError('one part of a multi-file book is missing');
  });
  registry.define(
    'the book is flagged partial and available parts remain listed',
    (ctx, args) {
      throw UnimplementedError(
        'the book is flagged partial and available parts remain listed',
      );
    },
  );
  registry.define('the library holds many books', (ctx, args) {
    throw UnimplementedError('the library holds many books');
  });
  registry.define(
    'the missing-file check runs in the background and the list appears immediately',
    (ctx, args) {
      throw UnimplementedError(
        'the missing-file check runs in the background and the list appears immediately',
      );
    },
  );
  registry.define('a position of {string} is recorded for a book', (ctx, args) {
    throw UnimplementedError('a position of {string} is recorded for a book');
  });
  registry.define(
    'after restart the book shows the matching progress percent',
    (ctx, args) {
      throw UnimplementedError(
        'after restart the book shows the matching progress percent',
      );
    },
  );
  registry.define(
    'a stored position exceeds the book duration, for example after a file was replaced',
    (ctx, args) {
      throw UnimplementedError(
        'a stored position exceeds the book duration, for example after a file was replaced',
      );
    },
  );
  registry.define('it is clamped to the duration', (ctx, args) {
    throw UnimplementedError('it is clamped to the duration');
  });
  registry.define('positions are recorded every few seconds', (ctx, args) {
    throw UnimplementedError('positions are recorded every few seconds');
  });
  registry.define('the library list does not visibly stutter', (ctx, args) {
    throw UnimplementedError('the library list does not visibly stutter');
  });
  registry.define('book {string} was played after book {string}', (ctx, args) {
    throw UnimplementedError('book {string} was played after book {string}');
  });
  registry.define('the last played book is requested', (ctx, args) {
    throw UnimplementedError('the last played book is requested');
  });
  registry.define('book {string} is returned', (ctx, args) {
    throw UnimplementedError('book {string} is returned');
  });
  registry.define(
    'book {string} has speed {double} and was paused at {string} two hours ago',
    (ctx, args) {
      throw UnimplementedError(
        'book {string} has speed {double} and was paused at {string} two hours ago',
      );
    },
  );
  registry.define('the app is restarted', (ctx, args) {
    throw UnimplementedError('the app is restarted');
  });
  registry.define('the speed and the pause time are still stored', (ctx, args) {
    throw UnimplementedError('the speed and the pause time are still stored');
  });
  registry.define('a book was marked finished at {string}', (ctx, args) {
    throw UnimplementedError('a book was marked finished at {string}');
  });
  registry.define('it is marked unfinished', (ctx, args) {
    throw UnimplementedError('it is marked unfinished');
  });
  registry.define('its position is {string} again', (ctx, args) {
    throw UnimplementedError('its position is {string} again');
  });
  registry.define(
    'a database at the previous schema version with books and positions',
    (ctx, args) {
      throw UnimplementedError(
        'a database at the previous schema version with books and positions',
      );
    },
  );
  registry.define('the new app version launches', (ctx, args) {
    throw UnimplementedError('the new app version launches');
  });
  registry.define(
    'the schema is migrated and all books and positions are intact',
    (ctx, args) {
      throw UnimplementedError(
        'the schema is migrated and all books and positions are intact',
      );
    },
  );
  registry.define('a migration is about to run', (ctx, args) {
    throw UnimplementedError('a migration is about to run');
  });
  registry.define(
    'a copy of the database is kept until the migration succeeds',
    (ctx, args) {
      throw UnimplementedError(
        'a copy of the database is kept until the migration succeeds',
      );
    },
  );
  registry.define('the user changes the theme and relaunches', (ctx, args) {
    throw UnimplementedError('the user changes the theme and relaunches');
  });
  registry.define('the theme is retained', (ctx, args) {
    throw UnimplementedError('the theme is retained');
  });
  registry.define(
    'the user chose the theme mode with the app shell setting before the settings store existed',
    (ctx, args) {
      throw UnimplementedError(
        'the user chose the theme mode with the app shell setting before the settings store existed',
      );
    },
  );
  registry.define('the app first starts with the settings store', (ctx, args) {
    throw UnimplementedError('the app first starts with the settings store');
  });
  registry.define(
    'the same theme mode is kept and stored in the settings store',
    (ctx, args) {
      throw UnimplementedError(
        'the same theme mode is kept and stored in the settings store',
      );
    },
  );
  registry.define('the store contains a setting key the app does not know', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'the store contains a setting key the app does not know',
    );
  });
  registry.define('it is ignored and kept intact', (ctx, args) {
    throw UnimplementedError('it is ignored and kept intact');
  });
  registry.define('a book is renamed and moved to another folder', (ctx, args) {
    throw UnimplementedError('a book is renamed and moved to another folder');
  });
  registry.define('its identifier and progress are unchanged', (ctx, args) {
    throw UnimplementedError('its identifier and progress are unchanged');
  });
  registry.define('a backup is restored', (ctx, args) {
    throw UnimplementedError('a backup is restored');
  });
  registry.define('books keep the identifiers they had when exported', (
    ctx,
    args,
  ) {
    throw UnimplementedError(
      'books keep the identifiers they had when exported',
    );
  });
}
