# Playback device checklist

How background playback works in Golpo, and the checks that only a real device
can show. Part A describes the code as it is today. Part B is the numbered
checklist of every playback scenario that needs a device. Part C keeps the
earlier owner-run sections (output switcher, Nearby devices, mixing, route
kinds) as they were written.

The list in Part B cannot go stale: `make check` runs
`tools/guardrails/test/playback-device-checklist.test.mjs`, which fails when a
scenario tagged `@owner-run` in a playback feature file has no check here, or
when a check names a scenario that is not in the playback specs (see "Keeping
this list current" at the end of Part B).

## Part A. How background playback works

The OpenSpec design (`openspec/changes/add-playback/design.md`) is the plan;
this part describes what the code does. Where they differ, the code wins and
the difference is listed at the end of this part. Native configuration
(manifest entries, permissions, the notification channel) is tabled in
`docs/platform-config.md`.

### Components

| Layer | Where | What it does |
|---|---|---|
| Playback domain (pure Dart) | `packages/golpo_core/lib/playback/` | `PlaybackEngine` (the state machine; commands run one at a time), `BookTimeline` (files and chapters to one book position), `PositionSaver`, `PlayQueue`, `SleepTimer`, `MediaSessionController` and `MediaButtonController` (what the media controls show and do), `AudioSessionController` (interruption policy), `PlaybackRestorer`, `SleepTimerCountdown` and `SleepTimerNotifications`. No Flutter imports; the audio backend, store, clock and notifier are interfaces. |
| Audio backend | `app/lib/platform/audio/just_audio_backend.dart`, `audio_player_port.dart` | `JustAudioBackend` over one just_audio `AudioPlayer`. A book's files are the player's playlist (`setAudioSources`; ExoPlayer and AVQueuePlayer hand over between files without a gap). Speed keeps the pitch. Boost is an Android `LoudnessEnhancer`, absent on iOS. just_audio's own interruption, becoming-noisy and session-activation handling is switched off. |
| Audio session | `audio_session_adapter.dart`, `spoken_audio_session.dart` | `AudioSessionAdapter` is the one owner of the platform audio session (iOS category `playback`, mode `spokenAudio`; Android usage media, content type speech). It is configured and activated lazily, at the first load and before every play. |
| Media session | `golpo_audio_handler.dart`, `audio_service_setup.dart` | `GolpoAudioHandler` is the `audio_service` handler: the one bridge between the platform media session and the engine. It owns neither the player nor the engine; it is attached to the engine and forwards every command. `AudioService.init` runs once per process, lazily (see "What survives"). |
| Wiring | `app/lib/features/player/player_providers.dart`, `sleep_timer_providers.dart`, `playback_restore.dart`, `player_lifecycle.dart`, `notification_taps.dart` | Riverpod providers create the engine, the handler, the sleep timer and the queue in one scope; the restore, lifecycle and tap hooks. |
| Android native | `app/android/app/src/main/` | `AudioService` foreground service (type `mediaPlayback`), `MediaButtonReceiver`, `MainActivity` extends `AudioServiceActivity` (UI and service share one Flutter engine), the flutter_local_notifications `ActionBroadcastReceiver`, and small channels: notification permission, Nearby devices, output switcher, system volume, artwork. |
| iOS native | `app/ios/Runner/Info.plist` | `UIBackgroundModes` = `audio`. There is no Swift code for playback: the `audio_service` plugin owns the now-playing card and the remote commands, `audio_session` owns the `AVAudioSession`. |

### One isolate

The engine, the handler, the sleep timer and the play queue all live in the
main isolate, in one Riverpod scope. There is no separate audio isolate and no
headless entry point of its own. The only second isolate is the one the
notification plugin starts for a sleep timer button that does not open the app;
it only forwards the tap to the main isolate (through a named port) and does
nothing when no main isolate is running.

### Who owns the position, and when it is saved

The engine owns the position. It follows the backend's position and file-index
events, maps them to a book position through the timeline and publishes it in
its state; the UI, the media session and the sleep timer all read that state.
`PositionSaver` is the only writer. It writes through `PlaybackStore` (the
library's progress store) and flushes every write, so a kill right after a save
does not lose it. A save happens:

- while playing, every 5 seconds of audio or of wall time, whichever comes first
  (so every 2.5 s of wall time at 2x), which bounds the loss after a crash to 5 s;
- on pause, seek (including smart rewind), chapter change, speed change, book
  switch, end of book, error and unload;
- when the app leaves the screen: `PlayerLifecycleHook` calls
  `PlaybackEngine.onAppPaused` on `paused` and `hidden` and `onAppDetached` on
  `detached`, and the media session's task-removed handler saves too.

The saver also records the time of the last pause while playing, so smart
rewind after a crash measures from the last save, never from a stale pause.
Playback itself is never touched by the lifecycle hook.

### What survives the UI being closed

- **Playing, UI swiped away (Android).** The foreground service and the engine
  go on; the media notification stays; the position is saved.
- **Paused, UI swiped away or notification swiped away.** The position is
  saved and the session ends (the notification goes). With a short delay
  (1.5 s) after "stop", so that hiding the card in the system media controls
  does not turn it into a resume card.
- **Process killed (Android).** The system media controls keep a resume card
  for the paused book (the handler answers the "recent" root with the last
  book as one playable item; it offers nothing for a finished or deleted
  book). Its play button, a headset play press or the notification's play
  button starts the service and a Flutter engine without any activity, which
  runs `main`. The post-frame restore (`playbackRestoreProvider`) loads the
  last book at its saved position and speed, paused; `AudioService.init` then
  runs, audio_service hands over the queued press, and the handler runs it
  once the engine is attached (`deliverPending`). When the activity opens
  later it joins the same engine. If the press found its book gone, the app
  shows "Nothing to resume".
- **Process killed (iOS).** A killed app gets no remote commands. Opening the
  app restores the last book, paused, in the mini player; nothing autoplays.
- **Never restored:** the sleep timer.

### How notification and lock-screen actions reach the engine

Platform control (notification button, lock-screen card, Control Centre,
headset or Bluetooth key) goes to the `audio_service` plugin, which calls the
handler: `play`, `pause`, `seek`, `rewind`, `fastForward`, `skipToNext`,
`skipToPrevious`, `stop`, `click` (headset keys), `customAction` (Add
bookmark). The handler passes each to `MediaSessionController.handle`, which
calls the engine (skip amounts are the engine's configured intervals, next and
previous are chapters). Headset hook presses go through `MediaButtonController`:
a single press toggles after a 400 ms window, a double press is next chapter,
and play with no book loaded starts the most recently listened book. State flows
back the other way: the engine's state goes through `MediaSessionController`
(which throttles) to `publishItem` and `publishState`, which `audio_service`
turns into the notification, the lock-screen card and the Android media
session. Tapping the notification body starts `MainActivity` with audio_service's
click action; `notification_taps.dart` opens the player.

The Android notification shows the title, "Chapter N · Author", the cover (or a
generated default), a seek bar, the output route in its description, and the
actions previous, rewind, play or pause, forward, next, with Add bookmark as a
custom action. On Android 13 and later the system lays the buttons out itself
(see `docs/platform-config.md`). On iOS the card has rewind, play or pause and
forward with the configured intervals, and a scrubber. `audio_service` reads the
intervals once, so after the user changes one the handler sends its `configure`
call again and republishes the state with rewind and forward left out and then
back in, which makes the plugin set the new preferred intervals on the card
(`GolpoAudioHandler.configureSkipIntervals`, task 2.12). Chapter commands
(next and previous track) are enabled only while a Bluetooth, wired or car
route is current, and switch live with the route; on the phone speaker the card
keeps its skip buttons.

### Interruptions, focus and output changes

`AudioSessionController` is the single owner of what the system does to
playback. A call, alarm or assistant pauses the book and resumes it when the
system says resuming is allowed; another app taking focus for good pauses and
never resumes (with "Mix with other audio" on, the book keeps playing and asks
for its "may duck" focus again, so its media card stays); a short notification
sound lowers the volume and restores it. Headphones unplugged or a Bluetooth
device gone (becoming noisy) pauses, and never resumes on reconnect, and the
engine never moves to the speaker by itself. A deliberate switch in "Play on"
holds a guard so that the route change it causes is not read as an unplug.
Every pause caused this way goes through the engine, so the position is saved
and smart rewind sees the pause. The notification permission (Android 13+) is
asked at the first play, beside playback, which never waits for the answer;
a denial keeps playback and the lock-screen controls.

Output routes: `route_observer.dart` maps `audio_session`'s device lists to an
`OutputRoute` (kind phone speaker, wired headphones, Bluetooth, car, AirPlay,
Cast or unknown, with the device name when the platform gives it). On Android
the route is passed to the handler for the notification. The "Play on" picker
and `OutputSwitcherChannel.kt` (MediaRouter2 and the system output switcher by
API level) move audio; Cast goes through `OutputCoordinator` and a platform
`CastClient`.

Cast session (Android only, `cast_session_providers.dart`): the engine's
backend is an `OutputAudioBackend` around the phone's player, and
`RemotePlaybackSession` lives as long as the engine. While a speaker plays,
interruptions and unplugged headphones on the phone do not touch the book. A
session that outlived a killed app is ended, not picked up: the first play on
the phone waits for that, and is refused once with an explanation when the
speaker cannot be reached.

### The sleep timer's place

`sleepTimerProvider` creates one `SleepTimer` next to the engine in the same
scope, so it keeps counting with no UI. It counts wall-clock time while the
engine plays, fades the volume through the engine's fade gain, and on expiry
pauses the engine (which saves the position). On Android `SleepTimerCountdown`
posts the countdown notification for the last 5 minutes and handles "Add 10
min" and "Turn off" in the main isolate. The handler holds a reference to the
timer (`GolpoAudioHandler.sleepTimer`) but nothing in it uses it yet. The timer
is not restored after a kill. Shake-to-extend is hidden because the app has no
sensor adapter (`shakeAvailableProvider` is false), and the iOS notification
after the pause is not built yet.

### The queue's place

`PlayQueue` belongs to the engine and is stored in the library database, so it
survives a restart. When the last file ends the engine marks the book finished
and, with auto-play on, loads and plays the queue's head, else the next book in
the folder. That runs inside the engine, so it works with the screen locked and
no UI, with no extra service.

### Where the design and the code differ

The code is documented above. The differences from `design.md`:

1. Design 5, 7 and 11 put the sleep timer, the action receivers and a "headless
   entry point" in the audio handler's isolate. In the code everything is in
   the main isolate; a killed app is restarted by audio_service with an
   activity-less Flutter engine running `main`; the plugin's background isolate
   only forwards the sleep timer's buttons.
2. Design 2 says a `ConcatenatingAudioSource`; the code uses just_audio's
   `setAudioSources` (the same playlist; the class is deprecated).
3. Design 5 names a shake plugin in `app/lib/platform/shake/`; it does not
   exist and the shake setting is hidden.
4. Design 11 has an iOS local notification when the sleep timer pauses; not
   built (scenarios tagged `@wip`).
5. Design 12 and 17 say four output kinds and AirPlay as "speaker"; the code has
   phone speaker, wired headphones, Bluetooth, car, AirPlay, Cast and unknown.
6. Design 13 says an iOS `RoutePickerView.swift` platform view; there is no
   Swift file for it yet.
7. Design 3 says writes are debounced to one in flight; the code queues writes
   (newest coalesced), runs them one at a time and flushes each.

## Part B. The checklist

### How to use it

Run on real devices; agents do not run these. Record the result under each
check: tick pass or fail and add the device, the OS version, the date and what
you saw. File a board task for every fail. Task 6.2 of `add-playback` is this
run: it is done when every check here is passed or filed.

Devices (write which one you used):

- **Tab** the Samsung Galaxy Tab S8 (SM-X700), One UI 8, Android 16.
- **Android 13+** an Android phone on Android 13 or 14 (API 33 or 34), for the
  notification permission and the media card layout.
- **Android 12-** an Android phone on Android 12 or older (API 26 to 32), for the
  older-Android paths. Skip a check that needs it if there is none and say so.
- **iPhone** an iPhone on iOS 16.1 or later (the project minimum); write the
  exact version.
- **Cast** a Chromecast or Google Cast speaker on the same Wi-Fi, if one is at
  hand. Cast is an Android feature (the iPhone has no Cast: it offers AirPlay
  through the system route picker). It is otherwise verified only against a
  simulated receiver, and its checks are then recorded as "simulated only".
- Accessories as a check names them: wired headphones (USB-C or an adapter),
  Bluetooth earbuds with a media button, AirPods, a second phone to call from.

End the process: on Android with a cable, `adb shell am kill me.nafiulis.golpo`
(the open flavour adds `.open`) while the app is in the background and paused:
it ends the process the way low memory does and keeps the system's media card.
Without a cable, swipe Golpo from Recents while paused and wait; Settings > Apps
> Golpo > Force stop also works but removes the system's resume card, so it
cannot show checks 33 and 37. On iPhone, swipe the app away in the app switcher.
The tool-assisted way is the owner's choice; record which you used.

Test book: the LibriVox "The Beacon Second Reader" by James Hiram Fassett
(`archive.org/details/beacon_second_reader_2006_librivox`). Download it outside
the repository. "Book" below means the 68 mp3 sections
(`beaconsecondreader_NN_fassett_64kb.mp3`), imported as one book, so it has many
files and chapters. "M4B" means the single file `BeconSecondReader_librivox.m4b`
(the file name is spelled that way), for a one-file book. Copy the files to the
device with the system Files app and import them with Golpo. Where a check says
"play", start the Book at a chapter that is not the first and not the last.

Each check has a heading `Check N. Scenario: <name>` with the scenario name as
written in the spec, then the fields Capability (the spec it belongs to),
Status, Device, Set up, Steps, Expect and Result. Status says whether the
behaviour exists: "Not built yet" means the scenario is still tagged `@wip` in
`features/` (the task is named): record "not built" and move on, and run the
check when the task lands. Where a check says "Not built" in Expect, the same
holds for that part.

### B1. Background playback

#### Check 1. Scenario: Lock the screen while playing
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and iPhone (iOS 16.1+).
- Set up: Book playing at 1x with the screen on.
- Steps: Press the power button to lock. Wait 2 minutes. Wake the screen.
- Expect: Audio never stopped or stuttered; the lock screen shows Golpo's controls with a moving position.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 2. Scenario: Switch to another app
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Book playing. Another app that makes no sound (Settings, a browser).
- Steps: Open the other app and use it for a minute, then return to Golpo.
- Expect: Audio continues the whole time; the position in the player matches what you heard.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 3. Scenario: Android notification keeps the service alive
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+.
- Set up: Book playing, Golpo's media notification visible.
- Steps: Open Recents and swipe Golpo away. Pull down the shade. Reopen Golpo from the launcher.
- Expect: Audio keeps playing, the media notification stays and still works (pause from it); Golpo reopens at the playing position. Also try it while paused: the swipe saves the position and the notification goes.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B2. Audio focus and interruptions

#### Check 4. Scenario: Phone call interrupts
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android phone with a SIM or calling over Wi-Fi (Android 13+), and iPhone. The Tab has no SIM: use a Wi-Fi call app or an alarm instead and say so.
- Set up: Book playing; a second phone to call from.
- Steps: Call the test device and let it ring, then answer it.
- Expect: Playback pauses when the call starts and Golpo saves the position (reopen the app after the call and compare).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 5. Scenario: Resume after the call
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: as check 4.
- Set up: Check 4 done, call still going.
- Steps: End the call.
- Expect: Playback resumes by itself, a little earlier than where it paused (smart rewind). Repeat after pressing pause yourself during the call: it must stay paused.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 6. Scenario: Another media app takes focus
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+; iPhone.
- Set up: "Mix with other audio" off (Settings > Playback settings). Book playing. A music app installed.
- Steps: Start music in the other app.
- Expect: The book pauses. When you pause the music, the book does not restart by itself.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 7. Scenario: Short notification sound
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+; iPhone.
- Set up: Book playing at a clear volume.
- Steps: Make a notification sound arrive (a message from another device, a timer or a calendar alert).
- Expect: The book gets quieter for the sound and returns to normal volume afterwards, without pausing.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B3. Becoming noisy

#### Check 8. Scenario: Unplug headphones
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) with wired headphones; iPhone with wired or adapter headphones.
- Set up: Book playing through wired headphones.
- Steps: Unplug them.
- Expect: Playback pauses and nothing plays on the speaker.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 9. Scenario: Bluetooth disconnects
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with Bluetooth earbuds.
- Set up: Book playing through the earbuds.
- Steps: Switch the earbuds off (or walk out of range).
- Expect: Playback pauses instead of moving to the speaker.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 10. Scenario: Reconnect does not resume
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: as checks 8 and 9.
- Set up: Playback paused by check 8 or 9.
- Steps: Plug the headphones in again, or switch the earbuds back on.
- Expect: Playback stays paused until you press play.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B4. System media controls (Android notification and lock screen)

#### Check 11. Scenario: Metadata shown
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+; iPhone.
- Set up: A book with a cover playing, then the screen locked.
- Steps: Wake the lock screen and look at the card.
- Expect: Title, author, chapter, cover and a scrubber.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 12. Scenario: Skip from the lock screen
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Skip forward set to 30 seconds (Settings > Playback settings). Book playing; screen locked.
- Steps: Tap skip forward on the lock screen card.
- Expect: The position advances 30 seconds (listen, or compare the time on unlock).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 13. Scenario: Skip follows a changed interval
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Change skip back to 20 seconds in settings; book playing.
- Steps: Tap skip back on the media controls without restarting the app.
- Expect: The position moves back 20 seconds. The label says 20 at once on Android; on iOS the lock-screen button should show the new interval after a moment (the app sends it to the system again, see Part A); if it keeps the old number, record that.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 14. Scenario: Tap opens the player
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+; iPhone.
- Set up: Book playing; Golpo in the background (and once with Golpo swiped from Recents on Android).
- Steps: Tap the body of the notification or lock-screen card.
- Expect: Golpo opens on the full-screen player for that book.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 15. Scenario: Book without a cover
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: A book with no cover (import a single mp3 with no embedded art).
- Steps: Play it and look at the notification or lock-screen card.
- Expect: Golpo's default artwork is shown, not an empty square.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 16. Scenario: Controls follow chapter changes
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Book playing near the end of a chapter; screen locked.
- Steps: Let playback cross into the next chapter.
- Expect: The card updates the chapter title and times.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B5. Android media notification

#### Check 17. Scenario: Content and actions
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+.
- Set up: Chapter 3 of the Book playing through Bluetooth earbuds.
- Steps: Expand the media notification.
- Expect: Title, "Chapter 3 · Author", the cover, the Bluetooth output chip described by the earbuds' name, a seek bar and the actions previous, rewind, play or pause, forward, next. On Android 13 and later Add bookmark may have no visible slot (known, `docs/platform-config.md`): record what shows.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 18. Scenario: Add bookmark from the notification
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android where the overflow action shows (record which).
- Set up: Book playing at about 12:30.
- Steps: Tap Add bookmark in the notification.
- Expect: A bookmark appears in Golpo's list at that position and playback continues; the control shows a check mark for a few seconds.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 19. Scenario: Chapter actions
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Playing in chapter 3.
- Steps: Tap next chapter in the notification.
- Expect: Playback moves to chapter 4 and the line reads "Chapter 4 · Author".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 20. Scenario: First and last chapter
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Playing in the last chapter.
- Steps: Look at the notification.
- Expect: Next chapter is not offered or is disabled.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 21. Scenario: Route changes
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) with Bluetooth earbuds.
- Set up: Playing through the earbuds; notification shows the Bluetooth icon.
- Steps: Choose "This phone" in Play on (or switch the earbuds off and press play).
- Expect: The notification shows the phone icon.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B6. iOS lock screen and Control Centre

#### Check 22. Scenario: Card content
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: Book playing on the speaker.
- Steps: Open Control Centre.
- Expect: Cover, title, chapter and author, a scrubber, rewind, play or pause and forward.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 23. Scenario: No output icon on the lock screen
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone with Bluetooth earbuds.
- Set up: Book playing through the earbuds; screen locked.
- Steps: Look at the card.
- Expect: Golpo adds no output icon of its own (the system's AirPlay control is the system's).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 24. Scenario: Chapter commands on a headset
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone with Bluetooth earbuds that have a next button (or AirPods double tap).
- Set up: Playing through the earbuds.
- Steps: Press next on the earbuds.
- Expect: Playback moves to the next chapter.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 25. Scenario: Skip buttons on the speaker
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: Playing on the phone speaker; screen locked.
- Steps: Look at the card.
- Expect: It offers rewind and forward (the skip buttons), and the chapter commands are off.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 26. Scenario: Scrub from the lock screen
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone and Android (lock screen).
- Set up: Playing; screen locked.
- Steps: Drag the scrubber to 20:00.
- Expect: Playback seeks to 20:00.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 27. Scenario: Paused card stays
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone and Tab.
- Set up: Playing; screen locked.
- Steps: Pause from the lock screen and leave the screen locked for a minute.
- Expect: The card stays and play resumes playback.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B7. Headset and Bluetooth buttons

#### Check 28. Scenario: Single press toggles
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with a headset or earbuds with a button.
- Set up: Playing through the headset.
- Steps: Press the headset button once, then once more.
- Expect: The first press pauses (after a very short wait), the second plays.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 29. Scenario: Next track button
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with a Bluetooth remote or earbuds with a next button.
- Set up: Playing.
- Steps: Press next, then previous.
- Expect: Playback moves to the next chapter, then back.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 30. Scenario: Press with no book loaded
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and iPhone.
- Set up: Force-stop Golpo. A book played earlier. (Also try on a fresh install with no book played: nothing should happen.)
- Steps: Press play on the headset.
- Expect: Android: the most recently listened book starts. iOS: a killed app does not receive the press (open the app, then press).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B8. Output route display

#### Check 31. Scenario: Show the active route
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with Bluetooth earbuds named in settings.
- Set up: Playing through the earbuds.
- Steps: Look at the Output control; with a screen reader on, focus it.
- Expect: The Bluetooth icon with the label "Output: <earbuds name>, Bluetooth".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 32. Scenario: Route disappears
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Playing through earbuds; Output control shows Bluetooth.
- Steps: Switch the earbuds off, then press play.
- Expect: The control shows the icon of the new active route (the phone).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B9. Restore after process death

#### Check 33. Scenario: Resume from the notification after kill
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+. Not iOS.
- Set up: Book paused at about 10:00 from the app, Golpo in the background. End the process (see "End the process" above).
- Steps: Pull down the shade (a resume card for the book should still show); press play on the card, or press play on a headset.
- Expect: The last book plays from 10:00 without the app window opening (open it afterwards to see the player).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 34. Scenario: Sleep timer is not restored
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab.
- Set up: A 15 minute sleep timer running with the Book playing.
- Steps: End the process (see "End the process" above). Open Golpo.
- Expect: No sleep timer is active (the countdown and the timer chip are gone).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 35. Scenario: Reopen after kill
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Book paused at a known position; end the process (iPhone: swipe up in the app switcher).
- Steps: Open Golpo.
- Expect: The mini player shows the book at its saved position, paused; nothing starts by itself.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 36. Scenario: Last book was deleted
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Play a book briefly, delete it from the library, end the process.
- Steps: Open Golpo.
- Expect: No book is loaded and the mini player is hidden.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 37. Scenario: Paused book stays in the Android media controls after the process ends
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+.
- Set up: Book paused at 10:00, in the app and once from the notification.
- Steps: End the process without Force stop. Check the shade and the lock screen.
- Expect: The system media controls still offer the book at 10:00 and their play button resumes it without opening the app. Note if the system removes the card: record how the process ended.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 38. Scenario: No Android media controls for a finished or deleted book
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16).
- Set up: Let a short book finish, or delete the last played book, then end the process.
- Steps: Look at the shade and the lock screen; if a resume card shows, press play.
- Expect: Golpo offers no book. A press on a stale card shows "Nothing to resume".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B10. Car integration

#### Check 39. Scenario: No car integration
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: A car head unit or car-style Bluetooth receiver, with Tab or iPhone.
- Set up: Pair the phone with the car over Bluetooth.
- Steps: Play the Book and use the car's audio controls.
- Expect: Golpo behaves as an ordinary Bluetooth audio source: sound, play, pause and track buttons work; no Android Auto or CarPlay app appears.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B11. Notification permission

#### Check 40. Scenario: First play asks for permission
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android 13+ phone (API 33 or later); the Tab on Android 16.
- Set up: A fresh install, or Settings > Apps > Golpo > Permissions > Notifications reset.
- Steps: Launch Golpo (no prompt may appear). Play a book for the first time.
- Expect: Android asks for notification permission once, at the first play; playback does not wait for the answer.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 41. Scenario: Permission denied
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android 13+ phone and the Tab.
- Set up: Deny the permission in check 40.
- Steps: Play, then background the app for two minutes.
- Expect: Audio continues and Golpo asks nothing more during playback.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 42. Scenario: Lock-screen controls with permission denied
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android 13+ phone and the Tab.
- Set up: Permission denied; book playing; lock the device.
- Steps: Use play, pause, seek and skip on the lock-screen controls.
- Expect: They show and work.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 43. Scenario: Denied on iOS
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: Notification permission never granted (fresh install).
- Steps: Play, lock the phone.
- Expect: The lock-screen card works and no permission prompt appears for it.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B12. Silent switch and mixing

#### Check 44. Scenario: Silent switch on
- Capability: playback-background
- Status: Tagged `@owner-run`: no automated run, this check is the only test.
- Device: iPhone (this scenario is tagged `@owner-run`).
- Set up: Ring/silent switch set to silent; volume up.
- Steps: Play the Book.
- Expect: Audio is heard.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 45. Scenario: Mix with others
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and iPhone.
- Set up: Settings > Playback settings > "Mix with other audio" on; music playing in another app.
- Steps: Play the Book. Then pause and restart the music.
- Expect: Both play and the book is not paused by the music app. The Part C section "Golpo's media card while mixing" covers Golpo's card in the shade and is part of this check.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B13. Media control accessibility

#### Check 46. Scenario: Notification actions are labelled
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android 13+ with TalkBack on.
- Set up: Book playing; skip intervals 15 and 30.
- Steps: Swipe through the notification's actions.
- Expect: Each action has a spoken label; skip actions include the interval ("Rewind 15 seconds").
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 47. Scenario: Custom actions are labelled
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android 13+ with TalkBack on.
- Set up: As check 46.
- Steps: Focus Add bookmark and the chapter actions.
- Expect: They read "Add bookmark", "Previous chapter" and "Next chapter".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 48. Scenario: Notification content is readable
- Capability: playback-background
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android 13+ with TalkBack; iPhone with VoiceOver on the lock screen card.
- Set up: Book playing.
- Steps: Focus the notification.
- Expect: It reads the title, chapter, author and play state as one sentence.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B14. Sleep timer

#### Check 49. Scenario: Fade then pause
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Fade-out on (default). Book playing at a clear volume. Start a 1 minute custom timer.
- Steps: Listen through the last 30 seconds.
- Expect: The volume ramps down to silence, playback pauses, and the next play is at normal volume (not quiet).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 50. Scenario: Locked screen
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Start a 5 minute timer, then lock the screen.
- Steps: Leave the device alone for 5 minutes.
- Expect: Playback fades and pauses on time with the screen locked.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 51. Scenario: Process killed
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab.
- Set up: Timer running.
- Steps: End the process, then open Golpo.
- Expect: No timer is active.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 52. Scenario: Android countdown appears
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+ (notification permission granted).
- Set up: "Sleep timer" notifications on (Settings). Book playing. Start a 6 minute timer.
- Steps: Go to the home screen and wait until 5 minutes remain.
- Expect: A countdown notification on the "Sleep timer" channel shows the time left with "Add 10 minutes" and "Turn off sleep timer".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 53. Scenario: Add 10 min from the background
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Countdown notification showing, app in the background.
- Steps: Tap "Add 10 minutes".
- Expect: The timer gains 10 minutes, any fade is cancelled and the countdown updates without opening the app.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 54. Scenario: Turn off from the background
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Countdown notification showing and the screen locked.
- Steps: Tap "Turn off sleep timer" on the lock screen.
- Expect: The timer is cancelled, the notification goes away and playback continues.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 55. Scenario: Notification ends with the timer
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Countdown notification showing.
- Steps: Let the timer fire.
- Expect: The countdown notification is removed.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 56. Scenario: iOS notified after the pause
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: "Sleep timer" notifications on and allowed; Book playing; app in the background; a short timer.
- Steps: Let the timer pause playback.
- Expect: A notification "Sleep timer paused <book title>" is posted.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 57. Scenario: Tapping the iOS notification
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: The notification of check 56 shown.
- Steps: Tap it.
- Expect: The player opens, paused at the stopped position.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 58. Scenario: Type turned off
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Settings > Notifications > "Sleep timer" off. Start a 6 minute timer.
- Steps: Watch the final 5 minutes and the moment it fires.
- Expect: No notification on either platform and the timer still pauses playback.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 59. Scenario: Actions are accessible
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android 13+ with TalkBack.
- Set up: Countdown notification showing.
- Steps: Focus it and its buttons.
- Expect: It reads "Sleep timer, 4 minutes left" (with the time left) and the actions "Add 10 minutes" and "Turn off sleep timer".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 60. Scenario: Android channel
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+ (Android 8 or later needed).
- Set up: As check 52.
- Steps: Long-press the countdown notification, open its settings, or open Settings > Apps > Golpo > Notifications.
- Expect: It is on the "Sleep timer" channel; silencing the channel there silences it.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 61. Scenario: iOS asks at first timer
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone, fresh install.
- Set up: No notification permission asked yet.
- Steps: Launch (no prompt). Start a sleep timer for the first time.
- Expect: The permission prompt appears once, then never again.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 62. Scenario: Permission denied
- Capability: sleep-timer
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android 13+, and iPhone.
- Set up: Notification permission denied.
- Steps: Start a timer and let it run.
- Expect: The timer works (fade, pause) and no notification is shown.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 63. Scenario: Shake in the last minute
- Capability: sleep-timer
- Status: Not built: the app has no shake sensor adapter and the setting is hidden. Record "not built".
- Device: Tab and iPhone.
- Set up: Shake to extend on. Not built: Golpo has no shake sensor (the setting is hidden, `shakeAvailableProvider` is false).
- Steps: Confirm the setting is not shown; run the real check when a sensor adapter is added.
- Expect: Today, no shake setting. When built: a 15 minute timer with 40 seconds left is extended by 15 minutes and the fade is cancelled.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 64. Scenario: Shake after expiry
- Capability: sleep-timer
- Status: Not built: the app has no shake sensor adapter and the setting is hidden. Record "not built".
- Device: Tab and iPhone.
- Set up: As check 63; timer fired 10 seconds ago.
- Steps: Shake the phone.
- Expect: Not built. When built: playback resumes and a new timer starts.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 65. Scenario: Shake after expiry on iOS
- Capability: sleep-timer
- Status: Not built: the app has no shake sensor adapter and the setting is hidden. Record "not built".
- Device: iPhone.
- Set up: As check 64, app in the background when the timer fired.
- Steps: Shake the phone.
- Expect: Not built. When built: playback resumes only if the app is still running, otherwise the notification or the app is used.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B15. Playback engine on a device

#### Check 66. Scenario: Continuous playback across files
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: The Book (68 files). Seek to about 20 seconds before the end of a section. Headphones help you hear a gap.
- Steps: Let it cross two or three file boundaries, at 1x and at 1.5x.
- Expect: Playback continues into the next file with no audible gap or click and the position keeps moving.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 67. Scenario: Enable boost
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+. Android only.
- Set up: Settings > Playback settings > volume boost off; Book playing at a modest volume.
- Steps: Turn boost on while playing, then off.
- Expect: It is audibly louder with boost on, without breakup at normal speech volume.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 68. Scenario: No boost on iOS
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: Settings > Playback settings.
- Steps: Look for the boost setting.
- Expect: It is not shown on iOS.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 69. Scenario: Crash loses at most 5 seconds
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Book playing; note the position on the player (not the lock screen).
- Steps: Play at least 20 seconds, then end the process hard (Force stop on Android; app switcher swipe on iPhone). Reopen and read the position.
- Expect: The restored position is at most 5 seconds behind the last position you saw.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 70. Scenario: Queue takes precedence
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Two short books in a folder and a third elsewhere. Queue the third book. Play the first near its end with the screen locked.
- Steps: Let it finish.
- Expect: The queued third book starts by itself (not the second book in the folder), with the screen still locked.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 71. Scenario: Next book in the folder
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Two books in a folder, empty queue, auto-play on. Play the first near its end with the screen locked.
- Steps: Let it finish.
- Expect: The next book in the folder starts and the lock-screen card shows it.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 72. Scenario: Queue kept across a restart
- Capability: playback-engine
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Two books queued.
- Steps: End the process and reopen Golpo; open the queue.
- Expect: The same two books are queued in the same order.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B16. Player screen, bookmarks, queue UI

#### Check 73. Scenario: Rotate to landscape
- Capability: player-ui
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and iPhone.
- Set up: Book playing in the full-screen player.
- Steps: Rotate to landscape and back.
- Expect: Controls move to the right, cover and text to the left; playback does not pause or restart.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 74. Scenario: Rotate with a sheet open
- Capability: player-ui
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Open the sleep timer sheet (or the chapter list).
- Steps: Rotate.
- Expect: The sheet stays open, fits the height, and keeps its selection.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 75. Scenario: Reorder without drag
- Capability: player-ui
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab or Android with TalkBack; iPhone with VoiceOver.
- Set up: Three books in the queue.
- Steps: Open the item actions on the second row.
- Expect: "Move up" and "Move down" are offered and work.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 76. Scenario: Export
- Capability: bookmarks
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: A book with two or three bookmarks with notes.
- Steps: Export the bookmarks.
- Expect: The system share sheet offers a plain text file with one entry per bookmark (book title, time, chapter, note), and the text reads correctly in the app you share it to.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B17. Supported outputs and the output indicator

#### Check 77. Scenario: Wired headphones
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (USB-C headphones or adapter) and iPhone (Lightning or USB-C).
- Set up: Wired headphones plugged in.
- Steps: Play the Book.
- Expect: Audio comes from the headphones and the Output control shows the wired headphones kind.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 78. Scenario: AirPods
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone with AirPods; Tab with AirPods as a plain Bluetooth device.
- Set up: AirPods connected.
- Steps: Play the Book.
- Expect: Audio comes from the AirPods and the output kind is Bluetooth.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 79. Scenario: AirPlay on Android
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+.
- Set up: Book playing; an AirPlay speaker on the network if there is one.
- Steps: Open Play on.
- Expect: No AirPlay output is offered.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 80. Scenario: Icon for the current kind
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with Bluetooth earbuds named "AirPods Pro" (or note the real name).
- Set up: Playing through the earbuds.
- Steps: Open the full-screen player.
- Expect: The Output control shows the Bluetooth icon.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 81. Scenario: Accessible label
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with TalkBack; iPhone with VoiceOver.
- Set up: Playing through earbuds, screen reader on.
- Steps: Move focus to the Output control.
- Expect: It reads "Output: <name>, Bluetooth".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 82. Scenario: Mini player space
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: A small phone, or the Tab with the largest display size and font.
- Set up: Book loaded; leave the full-screen player so the mini player shows.
- Steps: Look at the mini player at a narrow width.
- Expect: The icon is omitted when it does not fit, and play or pause stays at least 44 by 44 points.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 83. Scenario: Android notification
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and Android 13+ with a Cast speaker (Cast needed).
- Set up: Playing on a Cast speaker named "Kitchen".
- Steps: Look at the media notification.
- Expect: It shows the speaker icon, not text alone. Before that, check the same with Bluetooth earbuds (the Bluetooth icon).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 84. Scenario: iOS lock screen
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-703`): record "not built" and re-run when the task lands.
- Device: iPhone with Bluetooth earbuds.
- Set up: Playing through the earbuds; screen locked.
- Steps: Look at the lock-screen card, then open the player.
- Expect: The card shows no output icon and the player still shows one.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 85. Scenario: Output changes
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with wired headphones.
- Set up: Playing on the speaker, player open.
- Steps: Plug the headphones in.
- Expect: Every indicator (player, mini player, Android notification) shows the headphones icon within a second or two.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B18. The Play on picker

#### Check 86. Scenario: Open the picker on Android
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) with AirPods and, if at hand, a Cast speaker.
- Set up: Nearby devices allowed (see Part C). Playing.
- Steps: Tap the Output control.
- Expect: "Play on" lists each output with icon, name and kind and marks the current one.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 87. Scenario: Open the picker on iOS
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone with AirPods, with a Cast speaker on the same Wi-Fi.
- Set up: Playing on AirPods.
- Steps: Tap the Output control.
- Expect: "Play on" lists AirPods as current, "This phone" and a button that opens the system picker, and no row for the Cast speaker (there is no Cast on iOS). iOS asks for nothing: no local network prompt.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 88. Scenario: Device appears on Android
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab.
- Set up: Playing; "Play on" open.
- Steps: Plug in wired headphones.
- Expect: A headphones row appears without reopening the sheet.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 89. Scenario: Current route changes on iOS
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: Playing; "Play on" open.
- Steps: Plug in wired headphones.
- Expect: The current row changes to headphones.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 90. Scenario: Device disappears
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Bluetooth earbuds (or a Cast speaker).
- Set up: "Play on" open, the device listed.
- Steps: Switch the device off.
- Expect: Its row is removed and the other rows stay.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 91. Scenario: Volume in the picker
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: "Play on" open, playing.
- Steps: Move the volume control.
- Expect: The volume of the current output changes (audibly, and in the system volume panel).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B19. Selecting an output

#### Check 92. Scenario: iOS Bluetooth
- Capability: audio-output
- Status: Device only (`@owner-run`): the widget test shows the button and the native view over it, never the system picker.
- Device: iPhone, light and dark appearance, once with VoiceOver on, once with Switch Control, once with the largest text size and once in landscape.
- Set up: Playing; Bluetooth or AirPlay devices nearby (AirPods or a Bluetooth speaker, an AirPlay speaker or Apple TV on the same Wi-Fi). Note whether iOS asked for anything (it must not: there is no local network prompt on iOS, from this button or anywhere in Golpo).
- Steps: Open "Play on". Touch the "AirPlay and Bluetooth" button with a finger. Pick a device in the system list, then close the list. Repeat with VoiceOver: swipe to the button, double-tap. Repeat with Switch Control: select the button.
- Expect: The button shows one icon and the words "AirPlay and Bluetooth" in readable colours, at least as tall as a finger; VoiceOver reads "AirPlay and Bluetooth, button" once (no second, unnamed element next to it); the system route picker opens each time and Golpo shows no row of its own for the AirPlay or Bluetooth devices; the audio does not stop or stutter when the list opens or closes; after picking a device the current row of the sheet changes to it without reopening; at the largest text size and in landscape the volume control and rows are still reachable.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 93. Scenario: Android switch
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) and Android 13+ with Bluetooth earbuds.
- Set up: Playing on the speaker with the earbuds connected as an option.
- Steps: Pick the earbuds in "Play on". Logcat lines start with `Output switch:` if you have a cable and `adb`; the owner may attach them.
- Expect: Audio moves to the earbuds through the system output switcher or MediaRouter. See Part C, "Android system output switcher".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 94. Scenario: Android switch back to the device speaker
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16).
- Set up: Playing through Bluetooth earbuds.
- Steps: Choose the row for this device in "Play on".
- Expect: Playback moves to the tablet speaker, continues from the same position without pausing, and the Output control shows the phone kind.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 95. Scenario: Older Android
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Android 12 or older phone (API 26 to 32).
- Set up: Playing; a Bluetooth device connected.
- Steps: Pick it in "Play on".
- Expect: The system output switcher (or the Bluetooth settings as the last resort) opens; moving audio there keeps playback going.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 96. Scenario: Speaker to AirPods
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone with AirPods; Tab with AirPods.
- Set up: The Book at 1.5x at about 12:00 on the speaker.
- Steps: Switch to the AirPods.
- Expect: Playback continues from about 12:00 at 1.5x after a pause of at most one second.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 97. Scenario: Switch while paused
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Playback paused at a known position.
- Steps: Switch output (earbuds, then back to the phone).
- Expect: It stays paused at the same position.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B20. Automatic route changes

#### Check 98. Scenario: Headphones connect
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with Bluetooth earbuds.
- Set up: Playing on the speaker.
- Steps: Connect the earbuds.
- Expect: Audio moves to them (as the platform normally does) and the indicator updates.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 99. Scenario: Current device disconnects
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone with Bluetooth earbuds; iPhone a second time with an AirPlay speaker or Apple TV.
- Set up: Playing through the earbuds (or the AirPlay speaker).
- Steps: Switch the earbuds off (or turn the AirPlay speaker off).
- Expect: Playback pauses and nothing plays on the speaker. On iPhone the route list shows only the current route, so Golpo's own code does not report a loss for Bluetooth or AirPlay; the pause comes from the system's route change (the becoming-noisy rule in Part A). If the book keeps playing on the iPhone speaker, record fail and file a task.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B21. Cast on a real receiver

Cast is an Android feature (none on iOS). It is otherwise verified against a
simulated receiver only. Run these when a Cast speaker is at hand; otherwise record "simulated only" and the date. Some
are tagged `@wip` (see the task named in the check): record "not built" for
those.

These parts exist only in the native code and no test can prove them without a
speaker, so look at them first:

- Kill Golpo (`adb shell am kill` or a crash, not a swipe) while "Kitchen"
  plays, open it and press play: "Kitchen" stops before the phone sounds. With
  "Kitchen" out of reach the first press shows an explanation instead.
- Play another app on "Kitchen", then choose it in Golpo: "in use by another
  app" with Take over and Cancel, and the other app plays on until Take over.
- Screen off for 30 minutes while a book from the phone plays on "Kitchen":
  it goes on (the phone serves the file and must keep Wi-Fi and CPU awake).
  Note the Android version: from Android 14 the system may ignore the Wi-Fi
  lock while the screen is off (design decision 23). While it plays,
  `adb shell dumpsys wifi` lists the lock `golpo:cast`; after a pause it does
  not.
- The volume buttons change "Kitchen" while Golpo shows.

#### Check 100. Scenario: Cast speaker lost
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on the Cast speaker "Kitchen".
- Steps: Unplug the speaker.
- Expect: Playback pauses on the phone at the last position and the picker shows the phone as current.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 101. Scenario: Start on a Cast speaker
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on the phone at about 20:00.
- Steps: Pick "Kitchen" in "Play on".
- Expect: "Kitchen" plays from about 20:00 and the phone is silent.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 102. Scenario: Start on AirPlay
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-712`): record "not built" and re-run when the task lands.
- Device: iPhone with an AirPlay speaker or Apple TV.
- Set up: Playing on the iPhone.
- Steps: Pick the AirPlay speaker in the system picker.
- Expect: The speaker plays and Golpo shows it as the current output.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 103. Scenario: Controller stays on Android
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Send the app to the background and use the notification controls.
- Expect: Playback continues and the controls stay available.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 104. Scenario: AirPlay stays in the background on iOS
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-712`): record "not built" and re-run when the task lands.
- Device: iPhone with an AirPlay speaker.
- Set up: Playing on the AirPlay speaker.
- Steps: Send the app to the background, lock the phone, wait 2 minutes.
- Expect: Playback continues.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 105. Scenario: Seek on Cast
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Drag the scrubber to 30:00.
- Expect: "Kitchen" plays from 30:00.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 106. Scenario: Position saved remotely
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen" for 10 seconds at least.
- Steps: End the Golpo process; reopen it.
- Expect: The saved position is at most 5 seconds behind.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 107. Scenario: Speed within receiver support
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Pick 1.5x.
- Expect: The receiver plays at 1.5x.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 108. Scenario: Speed fallback
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Pick 3x.
- Expect: If the receiver clamps or ignores it, the control shows the reported speed with "Limited by this device", and the chosen speed returns on the phone.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 109. Scenario: Bookmark and lock screen
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Add a bookmark, then pause from the lock screen.
- Expect: The bookmark is stored at the remote position and "Kitchen" pauses.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 110. Scenario: Volume buttons
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen", app in the foreground.
- Steps: Press the phone's volume up button.
- Expect: The volume of "Kitchen" rises and the phone's media volume does not change.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 111. Scenario: Network drop
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Turn Wi-Fi off for 10 seconds, then on.
- Expect: Golpo shows "Reconnecting" and then resumes control of the same session.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 112. Scenario: Reconnect fails
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen".
- Steps: Leave Wi-Fi off for more than 30 seconds.
- Expect: Playback ends on the phone, paused at the last position, with an explanation.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 113. Scenario: Disconnect from Cast
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen" at about 45:10.
- Steps: Choose "This phone" in "Play on".
- Expect: The receiver stops and the phone is current, paused at about 45:10.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 114. Scenario: Receiver stopped elsewhere
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast and another phone.
- Set up: Playing on "Kitchen".
- Steps: Cast something else to "Kitchen" from the other phone.
- Expect: Golpo shows the phone as the output, paused at the last position.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 115. Scenario: Phone leaves Wi-Fi
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: A local (imported) book playing on "Kitchen".
- Steps: Move the phone to mobile data only (turn Wi-Fi off), then back to the same Wi-Fi.
- Expect: Playback pauses with "Phone is no longer on the same network" and resumes on rejoining.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 116. Scenario: Unsupported format
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: A book in a format the Default Media Receiver cannot play (for example WMA).
- Steps: Pick "Kitchen".
- Expect: It is not started, the book stays on the phone and the message names the format.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 117. Scenario: Smart rewind on Cast
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-712`): record "not built" and re-run when the task lands.
- Device: Tab with Cast.
- Set up: Playing on "Kitchen" at 10:00; pause for 2 hours (or set the smart rewind table for a short pause and wait that long).
- Steps: Resume.
- Expect: Playback restarts at 9:30 (as the table says).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 118. Scenario: Boost on Cast
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-712`): record "not built" and re-run when the task lands.
- Device: Tab with Cast (boost is Android only).
- Set up: Volume boost on; "Kitchen" current.
- Steps: Play.
- Expect: No boost is applied, the setting stays on and the picker notes "Boost unavailable on this output".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 119. Scenario: Boost on AirPlay
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-712`): record "not built" and re-run when the task lands.
- Device: iPhone with an AirPlay speaker. Note: the spec says boost applies, but iOS has no boost at all (check 68); record what the picker and the setting show.
- Set up: An AirPlay speaker current.
- Steps: Play.
- Expect: As the spec says, boost is applied; on iOS where the setting does not exist, record "not applicable".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 120. Scenario: Last Cast speaker
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: You cast to "Kitchen" last.
- Steps: Open "Play on" with "Kitchen" and a second speaker available.
- Expect: "Kitchen" is listed first among Cast devices.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 121. Scenario: No automatic cast
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with Cast.
- Set up: The last session was on "Kitchen"; the speaker is still on.
- Steps: Quit and launch Golpo; press play.
- Expect: Playback starts on the phone route.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B22. Permissions on first use

#### Check 122. Scenario: No prompt at launch
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-713`): record "not built" and re-run when the task lands.
- Device: Tab and iPhone, fresh install.
- Set up: A fresh install; local playback only.
- Steps: Launch Golpo and play a book. Do not open "Play on".
- Expect: No nearby devices prompt appears and, on iPhone, no local network prompt (Android: only the notification prompt at first play).
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 123. Scenario: Explanation first
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-713`): record "not built" and re-run when the task lands.
- Device: Tab, fresh install (iPhone has no such explanation).
- Set up: The permission never requested.
- Steps: Open "Play on" for the first time.
- Expect: An explanation is shown before the system prompt.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 124. Scenario: Permission denied
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-713`): record "not built" and re-run when the task lands.
- Device: Tab.
- Set up: Deny the permission.
- Steps: Open "Play on".
- Expect: Phone, wired and Bluetooth outputs work and a row explains how to allow Cast devices in settings. (`@wip PLY-713`.)
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 125. Scenario: Explanation before the Nearby devices prompt
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) with Bluetooth earbuds.
- Set up: Fresh install or app data cleared; Nearby devices not allowed.
- Steps: Open "Play on" for the first time. This is Part C, "Nearby devices permission", step 1.
- Expect: A one-line reason with Allow and Not now is shown and no system prompt has appeared yet.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 126. Scenario: Allowed Nearby devices moves playback directly
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16) with Bluetooth earbuds playing.
- Set up: The explanation of check 125 shown.
- Steps: Tap Allow, accept the system prompt, tap "This phone". (Part C, steps 2 and 3.)
- Expect: The earbuds are listed by name and the sound moves to the tablet speaker without opening the system switcher.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 127. Scenario: Declined Nearby devices keeps the system switcher
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16).
- Set up: App data cleared, explanation shown. (Part C, step 5.)
- Steps: Tap Not now, close the sheet, open "Play on" again, tap a row.
- Expect: The outputs are still listed, the row tap opens the system output switcher and the explanation does not come back.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 128. Scenario: Nearby devices declined for good
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab (Android 16).
- Set up: Refuse Android's Nearby devices prompt twice. (Part C, step 6.)
- Steps: Open "Play on".
- Expect: A line says it can be allowed in system settings, and its "Open settings" button opens Golpo's page there.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B23. Output errors

#### Check 129. Scenario: Device unavailable
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-714`): record "not built" and re-run when the task lands.
- Device: Tab with Cast.
- Set up: "Kitchen" listed, then switched off just before you pick it.
- Steps: Pick "Kitchen".
- Expect: "Kitchen is not available" is shown and playback stays on the current output. (`@wip PLY-714`.)
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 130. Scenario: Connection failed
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-714`): record "not built" and re-run when the task lands.
- Device: Tab with Cast.
- Set up: A receiver that listed but will not start a session (for example blocked on the router).
- Steps: Pick it and wait 15 seconds.
- Expect: An error with Retry is shown and playback continues where it was. (`@wip PLY-714`.)
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 131. Scenario: Receiver busy
- Capability: audio-output
- Status: Not built yet (`@wip @PLY-714`): record "not built" and re-run when the task lands.
- Device: Tab with Cast and another phone.
- Set up: "Kitchen" playing for another app.
- Steps: Pick "Kitchen".
- Expect: A message says it is in use and you can take over or cancel. (`@wip PLY-714`.)
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B24. Picker accessibility and landscape

#### Check 132. Scenario: Row label
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with TalkBack; iPhone with VoiceOver.
- Set up: "Play on" open, playing through earbuds.
- Steps: Move focus to the current row.
- Expect: It reads "<name>, Bluetooth, selected".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 133. Scenario: Announcement
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab with TalkBack; iPhone with VoiceOver.
- Set up: Screen reader on; playing on the speaker.
- Steps: Plug in wired headphones.
- Expect: It announces "Playing on headphones".
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 134. Scenario: Targets and text size
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: Text size at 200 percent (Android font size and display size at maximum; iOS Larger Text at maximum).
- Steps: Open "Play on".
- Expect: Names wrap without clipping and every row is at least 44 points tall.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 135. Scenario: Landscape picker
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab and iPhone.
- Set up: The player in landscape, playing.
- Steps: Tap the Output control.
- Expect: The picker opens without covering the transport controls beyond its panel and playback continues.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

#### Check 136. Scenario: Many outputs
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: Tab.
- Set up: Landscape with many outputs (use the debug fake list if the build has one; otherwise record "not run: needs eight outputs").
- Steps: Open the picker and scroll.
- Expect: The list scrolls and the volume control stays visible.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### B25. Wired, Bluetooth, AirPods and AirPlay on one iPhone and one Android phone

This section is the map for the four kinds of output the owner asked to see
on one iPhone and one Android phone or tablet. Record the result of each
check where it is written, with the device you used. Where a check names the
Tab, the Tab is the Android device; if you use an Android 13+ phone for it,
write that instead. Cast is not in this map: its checks are in B21 and are
recorded as "simulated only" unless a speaker is at hand.

Which control opens the output list: the **Output control** in the full-screen
player (in the landscape player too). It shows the icon and the name of the
kind, for example "Bluetooth", and its hint says "Opens the output list". The
mini player has the same control as an icon beside play and pause, but only
when the mini player is wide enough (about 340 points); on a narrow screen it
is not there, so open the full-screen player to change the output.

| Output | Android (the Tab, or an Android 13+ phone) | iPhone |
|---|---|---|
| Wired headphones | play: 77; unplug pauses: 8; plug in while playing: 85; row appears in "Play on": 88 | play: 77; unplug pauses: 8; plug in while playing: 85; current row changes: 89 |
| Bluetooth earbuds | icon: 80, label: 81; switch to them: 93; back to the speaker: 94; older Android: 95; off pauses: 9 and 99; reconnect does not resume: 10 | icon: 80, label: 81; "AirPlay and Bluetooth" button: 92; off pauses: 9 and 99; reconnect does not resume: 10 |
| AirPods | play: 78; speaker to AirPods at 1.5x: 96; switch while paused: 97 | play: 78; speaker to AirPods at 1.5x: 96; picker: 87 and 92; no icon on the lock screen: 84 (not built yet, `@wip PLY-703`) |
| AirPlay | no AirPlay output is offered: 79 | "AirPlay and Bluetooth" button: 92; off pauses: 99 (second run); playing on an AirPlay speaker: 102 and 104, and boost 119 (the AirPlay part of B21: no Cast speaker needed) |

Other checks that cover these outputs: 4 and 5 (a call), 6 (another app takes
focus), 98 (earbuds connect and audio moves), 137 (no Cast row on iPhone).

#### Check 137. Scenario: iOS never offers Cast
- Capability: audio-output
- Status: Feature scenario runs against fakes; this check is the device half.
- Device: iPhone.
- Set up: A Cast speaker on the same Wi-Fi if one is at hand. Without one, run the check anyway and note "no speaker": it then shows only that the picker offers nothing extra.
- Steps: Play a Book. Open "Play on". Watch the screen for any permission prompt. Then open the iOS Settings app and look for Golpo: there must be no Local Network entry.
- Expect: "Play on" lists the current route, "This phone" and the "AirPlay and Bluetooth" button, and no row for the Cast speaker. No local network prompt appears at any time.
- Result: [ ] pass  [ ] fail  Device, OS, date, notes:

### Keeping this list current

`tools/guardrails/test/playback-device-checklist.test.mjs` (part of
`make check`, through `tools/test.sh`) fails when:

- a scenario tagged `@owner-run` in the feature files of the playback
  capabilities (`playback-background`, `playback-engine`, `player-ui`,
  `sleep-timer`, `bookmarks`, `audio-output`) has no check in Part B with the
  same capability and scenario name;
- a check names a capability and scenario that are not in the playback specs
  (a rename or a removed scenario);
- two checks share a number or a name, or a check lacks one of its fields.

When you add a device-only scenario, tag it `@owner-run` and add its check
here; when you rename a spec scenario, rename its check.

## Part C. Earlier owner-run sections

These came before the numbered checklist and stay as they were written. Checks
94, 95, 128 to 131 and 45 point into them. The last section, "Golpo Open on an
iPhone: a short run", is newer: it is a 20 minute path through Part B for one
person with one iPhone.

### Audio output: Android system output switcher (PLY-718)

Run on the Samsung Galaxy Tab S8 (Android 16) with Bluetooth headphones, and
once on an older phone if one is at hand. Start a book first and let it play.
Logcat lines start with `Output switch:` and name the way it went.

1. Bluetooth connected, sound on the headphones. Open the player, tap the
   Output control, choose "This device" (the tablet) in Play on. Expect: the
   sound moves to the tablet speaker and keeps playing from the same position
   with no pause, the headphones stay connected, the Output control shows the
   phone kind, and the sheet marks the tablet row current.
2. Choose the headphones row in Play on. Expect: the sound moves back to them,
   still playing.
3. Without Nearby devices allowed (declined or not yet asked, see the next
   section): expect the system output switcher to open instead of a silent
   move (API 34 and later: the system output dialog; API 33: the media output
   panel; API 26 to 32: the legacy router move, else the Bluetooth settings).
   The Play on sheet closes when the switcher opens. Pick the speaker there and
   check playback continues without pausing.
4. Unplug test: switch off the headphones. Expect playback pauses (a real
   disconnect), and does not resume when they reconnect.

Record the Android version, the headphones and which way each step went
(moved, system switcher, failed).

### Audio output: Nearby devices permission (PLY-721)

Run on the Samsung Galaxy Tab S8 (Android 16) with Bluetooth headphones. Start
from a fresh install, or clear the app's data (this also clears the saved
answer). Launch the app and play a book: no permission prompt may appear at
launch, and the only prompt on the first play is the notification one.

1. Open the player, tap the Output control. Expect: Play on shows one line
   ("Allow Nearby devices so Golpo can show your Bluetooth headphones by name
   and switch to them in one tap.") with Allow and Not now, and no Android
   prompt yet.
2. Tap Allow. Expect: Android asks for Nearby devices; choose Allow. The line
   disappears and the headphones are listed by name.
3. With the headphones playing, choose "This phone" (the tablet). Expect: the
   sound moves to the tablet speaker in one tap, the Play on sheet stays open,
   playback does not pause and keeps the same position.
4. Choose the headphones row. Expect: the sound moves back, still playing.
5. Declined path: clear the app's data, repeat step 1, tap Not now. Expect:
   no Android prompt, and the sheet shows "Switching opens the system list."
   with Allow Nearby devices. Close and reopen Play on: the explanation does
   not return, only that quiet line. Choose a row: the system output switcher
   opens (the sheet closes) and the sound still moves when you pick there.
6. From that quiet line tap Allow Nearby devices, and refuse in Android's
   prompt. Expect: the quiet line stays. Tap it again and refuse again:
   expect the line "Nearby devices is off for Golpo. You can allow it in the
   system settings." with Open settings, which opens Golpo's page in Android
   settings. Allow Nearby devices there and come back: the line goes and the
   headphones are listed by name.

Record the Android version and, for each step, whether the sound moved
directly, through the system switcher, or not at all. Logcat lines start with
`Output switch:` and name the way it went (`mediaRouter2.transferTo` or
`mediaRouter2.selected` for a direct move).

### Background: Golpo's media card while mixing with other audio (PLY-605)

Re-run of first device test step 13.17 on the Samsung Galaxy Tab S8 (One UI
8, Android 16). Use a music app that shows its own media card (Samsung Music,
YouTube Music or Spotify). Before you start: Settings > Playback settings,
turn "Mix with other audio" on. Keep logcat running if you can
(`adb logcat | grep -i -E "audio session|focus"`).

1. Start music in the other app, then play a book in Golpo. Expect: both
   play (the music may get quieter), and Golpo's media card is in the
   notification shade and on the lock screen.
2. Pause the music in its own app, then start it again. Expect: the book
   keeps playing and Golpo's card stays in the shade and on the lock screen
   (the music's card may show too, or be the one in front: swipe the media
   carousel to check).
3. Pause the music again. Expect: Golpo's card is still there, shows Pause,
   and its buttons work (pause and play the book from the card).
4. Repeat steps 2 and 3 once more, then pause the book from Golpo's card.
   Expect: the paused card stays.
5. A call still pauses the book (as in 13.17). Turn the switch off
   afterwards.

Record for each step whether Golpo's card was in the shade, on the lock
screen, and which card was in front. If Golpo's card is gone at step 2 or 3,
also note whether the book was still audible and run
`adb shell dumpsys media_session` and `adb shell dumpsys audio` (the "Audio
Focus stack entries" part) at that moment and attach the output.

What the fix does: when another app takes the audio focus while Golpo mixes,
a book that is still playing asks again for its mixing ("may duck") focus, so
Golpo stays a focus holder with its session active and its notification in
the foreground. On the stock emulator (API 37) the card already stayed
without the fix, so only the tablet can confirm that One UI keeps it now.

### Audio output: route kinds on a real device (PLY-705)

Moved here from task 7.5 by the owner's decision of 2026-12-17: the route
mapping is covered by unit tests only, and automatic switching (PLY-707) is
built on it. Run on the Samsung Galaxy Tab S8 with a book playing.

1. Nothing connected. Expect: the Output control shows the tablet speaker.
2. Plug in wired headphones (USB-C or an adapter). Expect: the Output control
   changes to the wired kind within a second or two, and Play on lists them.
3. Unplug them, then connect Bluetooth headphones. Expect: the Output control
   changes to the Bluetooth kind, and Play on shows the headphones by name
   (with Nearby devices allowed) or as "Bluetooth" (without).
4. Disconnect the Bluetooth headphones. Expect: back to the tablet speaker.

Record what the Output control showed at each step. If a kind is wrong, save
`adb logcat` from that moment: lines starting with `Output route` or `Local
outputs` report read failures.

### Golpo Open on an iPhone: a short run

About 20 minutes, one person, one iPhone. Part B has 136 checks and nobody will
run them all on a phone. This run takes the ones that matter for the open build
(Golpo Open) and puts them in the order you do them in one sitting. Where a step
says "Part B check N", do that check's Steps and Expect from Part B. Nothing here has
been run on a real iPhone yet: write what you see, not what you expect.

What you need:

- An iPhone on iOS 16.1 or later, and a Mac with Xcode and your Apple signing
  set up (your Apple ID in AltStore or SideStore, or in Xcode).
- The open build on the phone. **There is no `make` command that installs the
  open edition on an iPhone** (`make install-android-open` exists for Android
  only; `make build-ios-open` makes a simulator build that cannot go on a
  phone). Today the way is `make release-ios-open TAG=v0.0.1-rc.1`, which on a
  Mac with Xcode writes an unsigned IPA to `build/release/ios-open/`; you then
  sign and install it with AltStore or SideStore, as
  [releasing.md](releasing.md) describes. The iPhone part of
  [installing-open.md](installing-open.md) is not written yet. The app is called
  "Golpo Open".
- A book made of several files, imported into Golpo Open: the LibriVox "Beacon
  Second Reader" from the top of Part B ("the Book", 68 mp3 files).
- Headphones with a plug or an adapter, or AirPods.
- For check 8, a second LibriVox book with several files that is not in your
  library yet.

Write the result under each check: pass or fail, the iOS version, the date and
what you saw. A fail goes on the board as a task.

1. **Start.** Open Golpo Open, play the Book from a chapter that is not the first
   and not the last, at 1x. Expect: sound, and the player shows the chapter you
   chose. Write down its title and number.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
2. **Screen locked for 5 minutes.** As Part B check 1, but wait 5 minutes with the
   screen locked, then wake it. Expect: no break, stutter or stop, and the
   position on the lock screen kept moving.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
3. **Another app.** As Part B check 2: use Settings or a browser for a minute, then go
   back. Expect: the sound never stopped and the position matches what you heard.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
4. **Lock screen and Control Centre.** With the Book playing, look at the lock
   screen, then open Control Centre. Expect: the right title and chapter, a
   scrubber, and the buttons as in Part B check 22. Press pause, wait a minute (the card
   stays, as in Part B check 27), press play. Drag the scrubber to about 20:00 (as Part B
   check 26). Press forward and rewind. Expect: each one does what it says, and what
   the card shows matches what you hear.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
5. **A file ends by itself while the phone is locked.** In Golpo, drag the
   position to about 20 seconds before the end of a chapter and note its number.
   Lock the screen and wait for the end. Why this check exists: when a file ended
   by itself, the iPhone could report the new file's position wrongly, so the app
   showed the chapter after the one that was playing; this was fixed but has only
   been seen on a simulator. Expect: the next chapter (the one right after your
   note, not the one after that) starts from its beginning with no gap (as Part B
   check 66), and the lock screen shows that chapter's title. Wake the phone: the app
   shows the same chapter, and its time counts up from near 0:00.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
6. **Close and reopen.** Let it play a little more, then pause, swipe Golpo away
   in the app switcher, wait 10 seconds, reopen it. Expect: the same chapter and
   about the same place (within a few seconds), not a chapter later or the start
   of the book.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
7. **Headphones come out.** Plug in wired headphones (or connect AirPods), play,
   then unplug them (or switch the AirPods off or leave the room). Do Part B check 8 for
   wired ones and Part B check 9 for AirPods. Expect: it pauses at once and nothing
   plays on the speaker; plugging them in again does not start it.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
8. **Start a download.** In Golpo Open start the second LibriVox book from the
   LibriVox source, with Golpo in front and the phone on Wi-Fi. Expect: progress
   moves in the Downloads tab. Let it run to about 20 per cent.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
9. **A download when Golpo is in the background, locked or swiped away.** What
   the iPhone really does today: an iPhone build of Golpo uses the simple
   download engine, which runs inside the app, only while the app is running
   (`useNativeTransferEngine` in
   `app/lib/features/downloads/transfer_engine_selection.dart`: on iPhone it is
   on only when the build is made with `GOLPO_NATIVE_TRANSFER=1`, and the IPA
   from `make release-ios-open` is not). The engine that keeps downloading in the
   background exists, but it has not been tried on an iPhone, so the owner keeps
   it off (see [downloads.md](downloads.md) and
   [ios-transfer-engine.md](ios-transfer-engine.md)). So do not expect a download
   to go on in the background. Do these in turn, each with the progress noted
   first, and write what happened:
   - Press Home, wait 1 minute, reopen. If a book is playing, iOS may keep Golpo
     alive, so also try it with nothing playing.
   - Lock the screen, wait 1 minute, unlock.
   - Swipe Golpo away in the app switcher, wait a minute, reopen.

   Expect: the download may stop or crawl while Golpo is away; that is how this
   build works and is not a fail. It is a fail if, once Golpo is open again, the
   download does not carry on by itself or by a tap on Resume, starts again from
   0 per cent, or the book does not play at the end. Also write down whether a
   lock-screen download progress card (Live Activity) showed.
   Result: [ ] pass  [ ] fail  iOS, date, notes:
10. **Optional, last: the background download engine.** Only if you want to try
    it. It needs a build made on purpose; the repository has no `make` target
    for it. On the Mac, with the iPhone plugged in and signing set up in Xcode,
    run:

    ```sh no-check
    cd app && fvm flutter run -d <iPhone> --flavor open \
      --dart-define=GOLPO_FLAVOUR=open \
      --dart-define=GOLPO_RELEASES_REPO=gamesbrainiac/golpo-releases \
      --dart-define=GOLPO_NATIVE_TRANSFER=1
    ```

    Then do check 9 of this run again with this build. Expect: the download goes on with the phone locked and
    when Golpo is in the app switcher, and a swipe away may let it go on too. For
    the full 12 steps of this engine, use the list at the end of
    [ios-transfer-engine.md](ios-transfer-engine.md).
    Result: [ ] pass  [ ] fail  [ ] not run  iOS, date, notes:

What a build signed with a free Apple ID cannot do. The repository states this
only in the iPhone requirements of the open edition
([the spec](../openspec/changes/add-open-distribution/specs/open-distribution-ios/spec.md)),
not yet in a guide to read, so check it against what AltStore tells you:

- It must be refreshed about every 7 days. AltStore does that when its companion
  on the Mac is reachable. The app works normally until the signature runs out.
  What a missed refresh looks like is not written down anywhere yet: note what
  you see if it happens.
- A free account limits how many apps and app ids can be active at a time. The
  Live Activity extension has its own app id, so a signing tool may remove it.
  Without it there is no download progress on the lock screen or in the Dynamic
  Island; progress still shows in the app and in the "download finished" and
  "needs attention" notifications, and downloads start and finish as usual.
- Features that need an entitlement a free account cannot hold are hidden or
  switched off with a plain explanation; the list is promised by the spec but is
  not written anywhere yet. Whether a free Apple ID grants the entitlements the
  app needs is not shown yet (see "What only a signed install can show" in
  [releasing.md](releasing.md)).

### A misbehaving plugin on a real iPhone (owner-run)

The journey `plugin-isolation` measures this on the Android tablet and passed
there. A simulator cannot show it (see `docs/device-tests.md`), so on a real
iPhone it is checked by ear and eye:

1. Install a plugin that computes without pause and start a book.
2. Search with that plugin, so that it runs, and scroll through the library.
3. Expected: the sound never stops or stutters, scrolling stays smooth, and
   the search ends with the message that the plugin took too long.
