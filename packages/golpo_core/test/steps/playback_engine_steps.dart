/// Step definitions for the `playback-engine` domain features. Steps of
/// implemented scenarios live in `playback_world.dart`; the rest throw until
/// the task named by the scenario's `@wip` tag implements them.
library;

import 'playback_error_steps.dart';
import 'playback_queue_steps.dart';
import 'playback_skip_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

void _pending(StepRegistry registry, String text) {
  registry.define(text, (ctx, args) {
    throw UnimplementedError(text);
  });
}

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
  for (final text in [
    // Play while downloading.
    'a downloading book whose first file is complete',
    'a downloading book with no complete file',
    'play is unavailable',
    'the book shows that it is downloading',
    'playback reaches the end of the last complete file while the download '
        'continues',
    'the next file is still incomplete',
    'the player shows a waiting state',
    'playback resumes automatically when the file completes',
    'the player is waiting for a file',
    '{int} seconds pass without progress',
    'the player shows that the download is stalled',
    'the player offers to keep waiting or stop',
  ]) {
    _pending(registry, text);
  }
}
