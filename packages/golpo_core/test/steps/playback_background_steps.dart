/// Step definitions for the `playback-background` domain features. Steps of
/// scenarios still tagged `@wip` throw until the task named by the tag
/// implements them. Steps shared with `playback-engine` (for example `a book
/// is playing`) are defined once in `playback_world.dart` and
/// `playback_engine_steps.dart`. The media session steps (PLY-203) are in
/// `playback_media_session_steps.dart`.
library;

import 'playback_media_session_steps.dart';
import 'registry.dart';

/// Registers the steps of `features/playback-background` tagged `@domain`.
void registerPlaybackBackgroundSteps(StepRegistry registry) {
  registerPlaybackMediaSessionSteps(registry);
  for (final text in [
    'chapter 3 of a book by {string} plays on a Bluetooth device {string}',
    'the media notification is expanded',
    'it shows the title, {string}, the cover, the Bluetooth icon described as {string}, a seek bar and the five actions',
    'a book is playing at 12:30',
    'the user taps {string} in the notification overflow',
    'a bookmark is created at 12:30 and playback continues',
    'the user taps next chapter in the notification',
    'playback moves to chapter 4 and the line reads {string}',
    'playback is in the last chapter',
    'the notification is shown',
    'the next chapter action is disabled',
    'the notification shows the Bluetooth icon for {string}',
    'audio moves to the phone speaker',
    'the notification shows the phone icon',
    'a call starts',
    'playback pauses and the position is saved',
    'playback was paused by a call and the call ends',
    'the system signals that resuming is allowed',
    'playback resumes',
    'a book is playing and another app starts music',
    'focus is lost permanently',
    'playback pauses and does not resume by itself',
    'a notification sound requests transient ducking',
    'the volume lowers briefly and then returns to normal',
    'a book is playing through wired headphones',
    'the headphones are unplugged',
    'playback pauses',
    'a book is playing through a Bluetooth headset',
    'the headset disconnects',
    'playback pauses instead of moving to the speaker',
    'playback was paused because headphones were unplugged',
    'they are plugged in again',
    'a book is playing and a headset is connected',
    'the user presses the headset button once',
    'a Bluetooth remote with a next button',
    'the user presses next',
    'playback moves to the next chapter',
    'no book has ever played',
    'a play button is pressed on a headset',
    'the most recently listened book starts, or nothing happens when there is none',
    'a book is playing on iOS',
    'Control Centre is opened',
    'it shows cover, title, chapter and author, a scrubber, rewind, play or pause and forward',
    'a book plays on iOS through a Bluetooth device',
    'the lock screen card is shown',
    'it has no output icon of its own',
    'a Bluetooth headset is the current output on iOS',
    'the headset next button is pressed',
    'the phone speaker is the current output on iOS',
    'it offers rewind and forward and the chapter commands are off',
    'the user drags the scrubber to 20:00',
    'playback seeks to 20:00',
    'the user pauses from the lock screen',
    'the screen stays locked',
    'the card remains and play resumes playback',
    'a screen reader is on and the notification is shown',
    'the actions are inspected',
    'each has a spoken label that includes the interval for skip actions',
    'a screen reader is on and the media notification is shown',
    'the add bookmark and chapter actions are inspected',
    'they read {string}, {string} and {string}',
    'a screen reader is on',
    'the media notification is focused',
    'it reads the title, chapter, author and play state as one sentence',
    'Android 13 and the permission was never requested',
    'the user starts playback for the first time',
    'the permission prompt is shown once',
    'the user denied the notification permission',
    'a book plays in the background',
    'audio continues and no further prompts appear during playback',
    'the notification permission is denied',
    'a book plays and the device is locked',
    'the lock-screen controls still show and work for play, pause, seek and skip',
    'iOS and notification permission was never granted',
    'the lock screen card works and no permission prompt is shown for it',
    'Android and the process was killed while paused at 10:00',
    'the user presses play on a headset or the notification',
    'the last book plays from 10:00',
    'a sleep timer was running when the process was killed',
    'the app restores state',
    'no sleep timer is active',
    'the iOS ring/silent switch is on silent',
    'the user plays a book',
    'audio is heard',
    'mixing with other audio is enabled and music is playing',
    'both play and the book is not paused by the music app',
  ]) {
    registry.define(text, (ctx, args) {
      throw UnimplementedError(text);
    });
  }
}
