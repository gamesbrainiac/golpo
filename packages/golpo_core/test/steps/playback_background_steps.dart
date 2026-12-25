/// Step definitions for the `playback-background` domain features. Steps of
/// scenarios still tagged `@wip` throw until the task named by the tag
/// implements them. Steps shared with `playback-engine` (for example `a book
/// is playing`) are defined once in `playback_world.dart` and
/// `playback_engine_steps.dart`. The media session steps (PLY-203) are in
/// `playback_media_session_steps.dart`; the headset button steps (PLY-205) in
/// `playback_media_button_steps.dart`; the Android notification steps
/// (PLY-211) in `playback_media_notification_steps.dart`; the interruption, becoming-noisy and
/// mixing steps (PLY-204) in `playback_audio_session_steps.dart`; the
/// notification permission steps (PLY-207) in
/// `playback_notification_permission_steps.dart`; the restore steps (PLY-208)
/// in `playback_restore_steps.dart`; the iOS lock-screen steps (PLY-212) in
/// `playback_ios_lock_screen_steps.dart`; the lock-screen
/// permission and accessibility steps (PLY-213) in
/// `playback_media_accessibility_steps.dart`.
library;

import 'playback_audio_session_steps.dart';
import 'playback_ios_lock_screen_steps.dart';
import 'playback_media_accessibility_steps.dart';
import 'playback_media_button_steps.dart';
import 'playback_media_notification_steps.dart';
import 'playback_media_session_steps.dart';
import 'playback_notification_permission_steps.dart';
import 'playback_restore_steps.dart';
import 'registry.dart';

/// Registers the steps of `features/playback-background` tagged `@domain`.
void registerPlaybackBackgroundSteps(StepRegistry registry) {
  registerPlaybackMediaSessionSteps(registry);
  registerPlaybackMediaNotificationSteps(registry);
  registerPlaybackAudioSessionSteps(registry);
  registerPlaybackMediaButtonSteps(registry);
  registerPlaybackNotificationPermissionSteps(registry);
  registerPlaybackRestoreSteps(registry);
  registerPlaybackIosLockScreenSteps(registry);
  registerPlaybackMediaAccessibilitySteps(registry);
  for (final text in [
    'the iOS ring/silent switch is on silent',
    'audio is heard',
  ]) {
    registry.define(text, (ctx, args) {
      throw UnimplementedError(text);
    });
  }
}
