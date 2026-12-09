/// Failing step definitions for the `playback-engine` domain features. Each
/// step throws until the task named by the scenario's `@wip` tag implements it.
library;

import 'registry.dart';

void _pending(StepRegistry registry, String text) {
  registry.define(text, (ctx, args) {
    throw UnimplementedError(text);
  });
}

/// Registers the steps of `features/playback-engine` tagged `@domain`.
void registerPlaybackEngineSteps(StepRegistry registry) {
  for (final text in [
    // Transport and seeking.
    'a book with a saved position of {string}',
    'a book is playing',
    'a book is paused',
    'a book that has never been played',
    'a book of duration {string}',
    'the user taps play',
    'the user pauses',
    'the user drags the scrubber to {string}',
    'the user seeks to {string}',
    'a seek to {string} is requested',
    'playback starts at {string}',
    'playback continues from {string}',
    'playback stops',
    'playback stays paused',
    'the position is unchanged',
    'the position becomes {string}',
    'the end-of-book behaviour applies',
    // Skip intervals.
    'default playback settings',
    'the forward skip interval is set to {int} seconds',
    'the position is {string}',
    'the user taps skip back',
    'the user taps skip forward',
    // Multi-file timeline.
    'a book of {int} files',
    'playback is near the end of file {int}',
    'file {int} ends',
    'file {int} starts',
    'the book position keeps increasing without reset',
    'a book whose second file starts at {string}',
    'file {int} plays from its offset {string}',
    'a file whose decoded duration differs from its stored duration',
    'playback reaches the end of that file',
    'the next file starts',
    'the timeline is corrected to the decoded duration',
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
  ]) {
    _pending(registry, text);
  }
}
