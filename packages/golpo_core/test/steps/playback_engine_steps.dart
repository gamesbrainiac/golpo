/// Step definitions for the `playback-engine` domain features. Steps of
/// implemented scenarios live in `playback_world.dart`; the rest throw until
/// the task named by the scenario's `@wip` tag implements them.
library;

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
  for (final text in [
    // Skip intervals.
    'default playback settings',
    'the forward skip interval is set to {int} seconds',
    'the position is {string}',
    'the user taps skip back',
    'the user taps skip forward',
    // Chapter navigation.
    'playback is in chapter {int} of {int}',
    'playback is {int} seconds into chapter {int}',
    'the user taps next chapter',
    'the user taps previous chapter',
    'playback starts at the beginning of chapter {int}',
    'playback restarts at the beginning of chapter {int}',
    'a book with no chapter metadata',
    'the book is opened',
    'each file is treated as a chapter named after the file, or the whole '
        'book is one chapter when it has a single file',
    // Remaining time.
    '{string} remain in the book',
    '{string} remain in the chapter',
    'the speed is {string}',
    'the remaining time is shown',
    'the remaining time reads {string}',
    'the remaining chapter time reads {string}',
    // Playback speed.
    'the user sets speed to {string}',
    'playback runs at speed {string}',
    'a speed of {string} is requested',
    'speed becomes {string}',
    'the global default speed is {string}',
    'book {string} is set to speed {string}',
    'book {string} is played and then book {string}',
    'book {string} plays at speed {string}',
    'book {string} has no own speed',
    'the user sets the global default to {string}',
    // Volume boost.
    'boost is off',
    'boost is on',
    'the user turns boost on',
    'output gain increases for the current and later books',
    'the app runs on iOS',
    'the playback settings are opened',
    'no volume boost setting is shown',
    'boost is still on',
    // Smart rewind.
    'playback was paused for {int} seconds at {string}',
    'playback was paused for {int} hours at {string}',
    'the user resumes',
    'playback restarts at {string}',
    'smart rewind is turned off',
    'the user resumes after a {int} hour pause',
    'playback continues at the paused position',
    'a pause of {int} hours at position {string}',
    // Queue and auto-play next.
    'a folder with books {int} to {int}',
    'auto-play is on',
    'auto-play is off',
    'book {int} is reaching its end',
    'book {int} finishes',
    'book {int} starts from its saved position',
    'book {string} is queued',
    'a next book exists in the folder',
    'the current book finishes',
    'book {string} starts',
    'a folder displayed in manual order as books {string}, {string}, {string}',
    'book {string} finishes',
    'a book finishes',
    'no other book starts',
    'the finished book is the last in its folder',
    'the queue is empty',
    // End of book.
    'playback is within the last chapter',
    'the end is reached with no next book',
    'the book is marked finished',
    'a finished book',
    'the book is no longer marked finished',
    // Position persistence.
    '{int} seconds of audio pass',
    'the stored position is within {int} seconds of the current position',
    'the stored position equals the paused position',
    'the process is killed',
    'the next start resumes at most {int} seconds before the kill position',
    // Missing and corrupt files.
    'a book whose first file was deleted',
    'an error naming the file appears',
    'nothing plays',
    'playback reaches a corrupt file {int} of {int}',
    'decoding fails',
    'playback pauses with an error',
    'the player offers to skip to file {int}',
    'the missing-file error is shown',
    'the file is restored',
    'the user taps retry',
    'playback starts',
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
