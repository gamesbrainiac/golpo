/// Entry point for the domain step definitions of `golpo_core`.
///
/// Plugin runtime capabilities have their steps in `golpo_plugin_host`
/// (see `domainSuiteOf` in `package:golpo_bdd`).
///
/// Add a function `void registerXxxSteps(StepRegistry registry)` in a file
/// next to this one and call it from [buildDomainRegistry].
library;

import 'ai_server_steps.dart';
import 'audio_output_steps.dart';
import 'book_acquisition_steps.dart';
import 'book_details_steps.dart';
import 'bookmarks_steps.dart';
import 'build_flavours_steps.dart';
import 'chapter_matching_estimate_steps.dart';
import 'chapter_matching_length_steps.dart';
import 'chapter_matching_shift_steps.dart';
import 'chapter_matching_steps.dart';
import 'companion_texts_steps.dart';
import 'downloads_copies_steps.dart';
import 'downloads_debrid_steps.dart';
import 'downloads_playback_steps.dart';
import 'downloads_preparing_entry_steps.dart';
import 'downloads_steps.dart';
import 'follow_the_audio_steps.dart';
import 'library_import_steps.dart';
import 'library_link_folder_steps.dart';
import 'library_link_import_steps.dart';
import 'library_link_steps.dart';
import 'library_organization_steps.dart';
import 'library_persistence_steps.dart';
import 'locate_by_listening_service_steps.dart';
import 'locate_by_listening_steps.dart';
import 'people_and_places_steps.dart';
import 'playback_background_steps.dart';
import 'playback_engine_steps.dart';
import 'read_aloud_steps.dart';
import 'registry.dart';
import 'search_to_listen_steps.dart';
import 'sleep_timer_steps.dart';
import 'summaries_steps.dart';
import 'text_reader_steps.dart';
import 'unified_search_steps.dart';

/// Builds the registry used to run `@domain` features.
StepRegistry buildDomainRegistry() {
  final registry = StepRegistry();
  registerPlaybackBackgroundSteps(registry);
  registerPeopleAndPlacesSteps(registry);
  registerAiServerSteps(registry);
  registerSummariesSteps(registry);
  registerReadAloudSteps(registry);
  registerAudioOutputSteps(registry);
  registerBookmarksSteps(registry);
  registerBuildFlavoursSteps(registry);
  registerChapterMatchingSteps(registry);
  registerChapterMatchingEstimateSteps(registry);
  registerChapterMatchingLengthSteps(registry);
  registerChapterMatchingShiftSteps(registry);
  registerPlaybackEngineSteps(registry);
  registerLibraryPersistenceSteps(registry);
  registerLibraryImportSteps(registry);
  registerLibraryLinkSteps(registry);
  registerLibraryLinkImportSteps(registry);
  registerLibraryLinkFolderSteps(registry);
  registerLibraryOrganizationSteps(registry);
  registerSleepTimerSteps(registry);
  registerUnifiedSearchSteps(registry);
  registerBookAcquisitionSteps(registry);
  registerBookDetailsSteps(registry);
  registerCompanionTextsSteps(registry);
  registerDownloadsSteps(registry);
  registerDownloadsCopiesSteps(registry);
  registerDownloadsDebridSteps(registry);
  registerDownloadsPlaybackSteps(registry);
  registerDownloadsPreparingEntrySteps(registry);
  registerFollowTheAudioSteps(registry);
  registerTextReaderSteps(registry);
  registerSearchToListenSteps(registry);
  registerLocateByListeningServiceSteps(registry);
  registerLocateByListeningSteps(registry);
  return registry;
}
