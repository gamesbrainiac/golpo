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
import 'library_storage_steps.dart';
import 'registry.dart';

/// Registers the steps of `features/library-organization` tagged `@domain`.
void registerLibraryOrganizationSteps(StepRegistry registry) {
  registerLibraryBindSteps(registry);
  registerLibraryFolderSteps(registry);
  registerLibraryDeleteSteps(registry);
  registerLibraryEditSteps(registry);
  registerLibrarySearchSteps(registry);
  registerLibrarySortSteps(registry);
  registerLibraryStorageSteps(registry);
}
