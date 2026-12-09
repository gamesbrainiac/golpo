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
  ]) {
    _pending(registry, text);
  }
}
