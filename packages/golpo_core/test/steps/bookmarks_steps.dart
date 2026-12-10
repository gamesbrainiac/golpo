/// Step definitions for the `bookmarks` domain features. Every step throws until
/// the task named by its scenario's `@wip` tag implements it.
library;

import 'registry.dart';

/// Registers the steps of `features/bookmarks` tagged `@domain`.
void registerBookmarksSteps(StepRegistry registry) {
  for (final text in [
    // Add a bookmark, bookmark data (PLY-502).
    'a book is at 1:02:10 in chapter 5',
    'the user taps add bookmark',
    'a bookmark at 1:02:10 is saved and a confirmation appears',
    'the user adds a bookmark with the note {string}',
    'the bookmark is saved with that note',
    'a manual bookmark exists at 1:02:10',
    'the user adds another at the same second',
    'no duplicate is created and the existing one is shown',
    'an automatic bookmark',
    'the user adds a note to it',
    'it becomes a manual bookmark and is no longer pruned',
    'a book with bookmarks',
    'the book is deleted from the library',
    'its bookmarks no longer exist',
    // Automatic bookmarks (PLY-503).
    'automatic bookmark on play is enabled',
    'automatic bookmark on skip is enabled',
    'automatic bookmarks are off',
    'the user starts playback',
    'the user starts playback at 10:00',
    'the user scrubs from 10:00 to 50:00',
    'an automatic bookmark at 10:00 is added',
    'a book has 20 automatic bookmarks',
    'another is created',
    'the oldest automatic bookmark is removed and manual bookmarks are untouched',
    'no bookmark is created',
    // Backup and restore (PLY-508).
    'a backup with bookmarks for a book',
    'the backup is imported and the book exists',
    'the bookmarks are restored for that book',
    'a backup entry for a book that is marked {string}',
    'it is restored',
    'its bookmarks are restored with it',
  ]) {
    registry.define(text, (ctx, args) {
      throw UnimplementedError(text);
    });
  }
}
