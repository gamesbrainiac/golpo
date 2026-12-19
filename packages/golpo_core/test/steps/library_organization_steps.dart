/// Failing step definitions for the `library-organization` domain features.
/// Each step throws until the task named by the scenario's `@wip` tag
/// implements it.
library;

import 'library_bind_steps.dart';
import 'library_delete_steps.dart';
import 'library_edit_steps.dart';
import 'library_folder_steps.dart';
import 'library_search_steps.dart';
import 'library_sort_steps.dart';
import 'registry.dart';

void _pending(StepRegistry registry, String text) {
  registry.define(text, (ctx, args) {
    throw UnimplementedError(text);
  });
}

/// Registers the steps of `features/library-organization` tagged `@domain`.
void registerLibraryOrganizationSteps(StepRegistry registry) {
  registerLibraryBindSteps(registry);
  registerLibraryFolderSteps(registry);
  registerLibraryDeleteSteps(registry);
  registerLibraryEditSteps(registry);
  registerLibrarySearchSteps(registry);
  registerLibrarySortSteps(registry);
  for (final text in [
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
