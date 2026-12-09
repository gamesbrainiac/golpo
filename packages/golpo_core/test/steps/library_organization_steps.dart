/// Failing step definitions for the `library-organization` domain features.
/// Each step throws until the task named by the scenario's `@wip` tag
/// implements it.
library;

import 'registry.dart';

void _pending(StepRegistry registry, String text) {
  registry.define(text, (ctx, args) {
    throw UnimplementedError(text);
  });
}

/// Registers the steps of `features/library-organization` tagged `@domain`.
void registerLibraryOrganizationSteps(StepRegistry registry) {
  for (final text in [
    'the current level has the books {string}, {string} and {string}',
    'the user binds the books {string}, {string} and {string}',
    'the current level lists {int} book',
    'the bound book has the parts {string}, {string} and {string} in order',
    'the current level has the books {string} and {string}',
    'binding the books {string} and {string} starts',
    'the user is asked for a title',
    'the proposed title is {string}',
    'a bound book {string} made of the books {string} and {string} with their own metadata',
    'the user unbinds the book {string}',
    'the current level lists the separate books {string} and {string}',
    'each part keeps its own metadata',
    'the current level has the book {string} and a folder {string}',
    'the user moves the book {string} into the folder {string}',
    'the current level no longer lists the book {string}',
    'the folder {string} contains the book {string}',
    'the folder {string} contains a folder {string}',
    'the user moves the folder {string} into the folder {string}',
    'the move is refused with a message',
    'the sort is set to manual',
    'the current level lists the books {string} and {string} in that order',
    'the user drags the book {string} above the book {string}',
    'the order is {string} then {string}',
    'the order is the same after the library is reopened',
    'the user creates a folder named {string}',
    'an empty folder {string} appears in the current level',
    'the current level has a folder named {string}',
    'the user names a folder {string} in the current level',
    'the name is rejected with a request for a different one',
    'the current level has the book {string} by {string}, the book {string} by {string} and the book {string} by {string}',
    'the user picks the sort {string}',
    'the items are ordered {string}, {string}, {string}',
    'the book {string} was played before the book {string}',
    'the user picked the sort {string}',
    'the sort {string} is applied',
    'the library has the book {string} in the folder path {string} and the book {string} in the root',
    'the user types {string} into the search',
    'the search lists the book {string} with the folder path {string}',
    'the search does not list the book {string}',
    'searching {string} also lists the book {string}',
    'the library has the book {string} by {string} and the book {string} by {string}',
    'the search lists the book {string}',
    'the library holds the book {string} at {int}% progress',
    'the user marks the book {string} finished',
    'the book {string} shows {int}% progress',
    'the book {string} is listed under the {string} filter',
    'the library holds the book {string} with an audio file',
    'the user changes the title of {string} to {string}',
    'the library lists the book {string}',
    'searching {string} lists the book {string}',
    'the audio file of the book is untouched',
    'the user picks an image of {int} by {int} pixels as the cover of {string}',
    'the book {string} uses that image as its cover',
    'the stored cover is scaled down to a bounded size',
    'the library holds the book {string} with a custom cover and an embedded cover',
    'the user removes the custom cover of {string}',
    'the book {string} shows its embedded cover',
    'the library holds the book {string} with progress, a bookmark and an audio file',
    'the user deletes the book {string} and confirms',
    'the book {string} is no longer in the library',
    'its progress and bookmark are removed',
    'its audio file is removed from the device',
    'the book {string} is loaded in the player',
    'playback stops and the player unloads the book before its audio file is removed',
    'the library holds the book {string} with an audio file that cannot be removed',
    'the book {string} is still in the library',
    'an error naming {string} is reported',
    'the library holds the book {string} whose files take {int} bytes',
    'the user opens the details of {string}',
    'the size of {string} is shown as {string}',
    'the library holds the book {string} taking {int} MB and the book {string} taking {int} GB',
    'the user opens the library storage details',
    'the total usage is shown as {string}',
    'the books are listed by size as {string}, {string}',
    'the device is offline',
  ]) {
    _pending(registry, text);
  }
}
