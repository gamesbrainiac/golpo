/// Step definitions for the `playback-engine` domain features. Steps of
/// implemented scenarios live in `playback_world.dart`; the rest throw until
/// the task named by the scenario's `@wip` tag implements them.
library;

import 'playback_download_steps.dart';
import 'playback_error_steps.dart';
import 'playback_queue_steps.dart';
import 'playback_skip_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

/// Registers the steps of `features/playback-engine` tagged `@domain`.
void registerPlaybackEngineSteps(StepRegistry registry) {
  registerPlaybackTransportSteps(registry);
  registerPlaybackMultiFileSteps(registry);
  registerPlaybackChapterSteps(registry);
  registerPlaybackSpeedSteps(registry);
  registerPlaybackBoostSteps(registry);
  registerPlaybackSmartRewindSteps(registry);
  registerPlaybackPersistenceSteps(registry);
  registerPlaybackErrorSteps(registry);
  registerPlaybackSkipSteps(registry);
  registerPlaybackQueueSteps(registry);
  registerPlaybackDownloadSteps(registry);
}
