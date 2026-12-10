# First device test: Samsung Galaxy Tab S8 (SM-X700)

This installs the debug build of Golpo on the tablet over USB and checks that it launches.
It needs the Mac toolchain (FVM and the Android SDK at `~/Library/Android/sdk`) and a USB-C
cable that carries data, not only power.

## 1. Prepare the tablet

1. Open Settings > About tablet > Software information.
2. Tap Build number seven times. Enter the lock screen PIN if asked. A message says
   Developer mode has been turned on.
3. Go back to Settings. Open the new Developer options entry and turn on USB debugging.

## 2. Connect it

1. Plug the tablet into the Mac with the USB-C cable.
2. On the tablet, accept the "Allow USB debugging?" prompt. Tick "Always allow from this
   computer" to avoid seeing it again.
3. Check from the Mac. `adb` is not on your PATH; the repo scripts add it, so use the SDK copy:

   ```
   ~/Library/Android/sdk/platform-tools/adb devices
   ```

   The tablet must be listed with the state `device`.

## 3. Install and launch

From the repo root:

```
make setup
make install-android
```

`make setup` reports whether the Android SDK and `adb` were found. `make install-android`
builds the debug APK, installs it with `adb install -r`, launches Golpo and checks the
process is running. The first build can take several minutes.

## What success looks like

The last line reads like this, and Golpo is open on the tablet:

```
OK: me.nafiulis.golpo running on SM-X700 (<serial>), pid <number>
```

For live development with hot reload, use `make run-android`. The debug APK is built at
`app/build/app/outputs/flutter-apk/app-debug.apk` (`make build-android-host` builds it
without a device).

## Hearing the first book

Added by PLY-113 (the just_audio backend). The player screen does not exist yet: a slim,
temporary "now playing" bar appears above the bottom navigation (or at the bottom of the
content beside the rail in landscape) once a book is playing.

1. Copy an audiobook to the tablet, for example into Downloads: an `.mp3` or `.m4b` file,
   or a folder of `.mp3` files (USB file transfer, or download it on the tablet).
2. Install and launch the debug build as in section 3 (`make install-android`).
3. In Library, tap the Add books button (the plus), choose "Choose audio files" (or
   "Choose a folder"), pick the file and wait for the import to finish. The book appears
   in the list.
4. Tap the book. Expected: sound within a second or two from the tablet speaker (turn the
   media volume up), and the bar shows the title and `elapsed / total` time counting up.
5. In the bar try Pause and Play, Skip back (15 s) and Skip forward (30 s); the time jumps
   by those amounts. For a folder book, skip or let it play over a file boundary: there
   should be no gap or click between files.
6. Tap another book: the first stops and the new one starts. Tap the first one again: it
   resumes where you left it (smart rewind may move it back a few seconds after a pause).
7. Lock the screen while it plays, wait at least two minutes, unlock.
8. Pull down the notification shade: a "Golpo" media notification shows the book title,
   the author, the chapter title (for a book with chapters), the cover (or a gold "G" on
   dark blue when the book has no cover) and a seek bar. Try its buttons: previous
   chapter, skip back 15 s, play/pause, skip forward 30 s, next chapter (the chapter
   buttons appear only for books with more than one chapter or file; next chapter
   disappears in the last chapter). The seek bar covers the current chapter for such
   books, the whole book otherwise. On the lock screen the same card appears.
9. While it plays, swipe Golpo away from recents: sound and notification continue. Pause
   from the notification, then swipe the notification away: it disappears and the sound
   stays stopped.

What to expect since the audio_service handler (task 2.3):

- Audio continues with the screen off and in other apps: playback runs in an Android
  foreground service while playing. On Android 13 and later, allow notifications when
  asked by the system (Settings, Apps, Golpo, Notifications if it never asked); the
  in-app prompt is task 2.7. Without the permission sound still continues and the
  lock-screen controls still work.
- The notification's play/pause, skip and chapter buttons, its seek bar, the lock screen
  and headset play/pause, next and previous all drive the same player as the app.
- When paused, the notification can be swiped away; Android may then end the app in the
  background after a while. The position is saved on pause and every 5 seconds of
  listening, so reopening and tapping the book continues where it stopped.
- Swiping Golpo away from recents while playing keeps playing; while paused it stops the
  notification.
- Still missing: the switch for mixing with other audio (settings screen, 3.10). The
  "Chapter N · Author" line, the output description, the Add bookmark action and tapping
  the notification to open the player (2.11) are in the "Media notification" section
  below. Resuming after Android killed the app is 2.8, below.
- Interruptions follow Golpo's own rules (2.4), listed under "Interruptions" below.
- If a file is missing or cannot be decoded the bar shows a one-line error with Retry
  (and Skip file when a later file exists).

### Media notification (2.11; not yet verified on a device)

Everything below is tested with fakes only (what Golpo publishes, what each action does,
the tap handling). What Android draws from it is only visible on the tablet, and it is
Android 13/14 (One UI) that decides it. Use a book with several chapters, an author and a
cover, and a second book without chapters. Play for a minute with the screen on, then pull
down the notification shade and expand the Golpo media card.

Lines and picture:

1. First line: the book title. Second line: `Chapter N · Author` with N the number of the
   chapter now playing (for example `Chapter 3 · Bram Stoker`), exactly with the middle dot.
   Cross into the next chapter (or tap next chapter): the line goes to N+1 within a second
   and the seek bar restarts. A book with one chapter or none shows the author alone
   (`Bram Stoker`); a book without an author shows `Chapter 3` alone.
2. The cover is the large picture; a book without a cover shows the gold "G" on dark blue.
3. The seek bar covers the current chapter (the whole book for a book without chapters):
   its left time starts at 0:00 at each chapter start, and dragging it moves playback.

Buttons (expanded card), left to right:

4. Previous chapter, skip back 15 s, pause (play when paused), skip forward 30 s, next
   chapter. Touch and hold or use TalkBack: each should read its label ("Previous chapter",
   "Skip back 15 seconds", "Pause", "Skip forward 30 seconds", "Next chapter"). Change the
   intervals in Settings > Playback to 20 and 45 and look again: the labels say 20 and 45
   and each press moves by that amount.
5. In the last chapter the next chapter button is gone (or greyed); in the first chapter
   previous stays (it restarts the chapter). A book without chapters shows only skip back,
   play/pause and skip forward.
6. The collapsed card shows three: skip back, play/pause, skip forward (on Android 13 and
   later the system chooses the collapsed layout itself, so note what you see).

Add bookmark:

7. Add bookmark is a custom action placed after the five buttons. Android 13 and later put
   previous, play/pause and next in fixed slots and fill the other slots with the custom
   actions in order (skip back, skip forward, then Add bookmark), so with all five buttons
   shown there may be NO slot for it on the card; in a book without chapters (no previous
   or next) there is. Report where, or whether, you can see a bookmark button (a bookmark
   with a plus). In the notification itself (not the card) before Android 13 it is not
   shown at all. This is the Android limit the design accepts; the bookmark button in the
   app is the reliable way.
8. If you can see it: note the position (say 12:30), tap it. Expected: the icon turns into
   a bookmark with a check mark for about 3 seconds, then back; playback never pauses. Open
   the book's bookmarks in the app: a bookmark at about 12:30 exists. Tap the button twice
   within the same second: still one bookmark, no error.
9. Same with the screen locked (if the button shows on the lock screen) and with the app
   swiped away from recents while playing.

Output:

10. Connect Bluetooth headphones named, say, "Buds". On Android 13 and later the card shows
    the output switcher chip (the system draws it from the active route and names it
    itself, "Buds" or the phone/tablet speaker); the app cannot set that icon. Before
    Android 13 the small line next to the app name reads `Output: Buds, Bluetooth`. Report
    what the chip shows, and whether it changes when you switch to the tablet speaker (the
    app-side description then reads `Output: Phone`; the player's own output control in the
    app shows the same route).

Tap to open:

11. From the background: play, press Home so Golpo is in the background (open another app
    if you like), pull down the shade and tap the card (not a button). Expected: Golpo comes
    to the front on the full-screen player for that book, not the Library; pressing back
    closes the player. Tap the card again while the player is open: nothing stacks (one
    back press leaves the player).
12. After the process was killed: pause at a noted position, press Home, run
    `~/Library/Android/sdk/platform-tools/adb shell am kill me.nafiulis.golpo`, check
    `adb shell pidof me.nafiulis.golpo` prints nothing and that the notification is still
    shown, then tap the body of the notification. Expected: Golpo opens on the full-screen
    player for the last book, at its saved position, paused (nothing starts playing by
    itself). If it opens on the Library instead, note it: the click is only delivered to the
    app after the media service started, so this is the case most likely to need a fix.
13. Lock screen: lock the tablet while playing, wake it and tap the media card body. Expected:
    after unlocking, Golpo shows the full-screen player.

Please report: the two lines as shown, which buttons were visible and where, whether Add
bookmark was visible and worked, what the output chip showed, and for each tap test whether
the player opened and how long it took.

### Interruptions (2.4; not yet verified on a device)

With a book playing (screen locked is fine):

1. Incoming call or alarm: call the tablet (a video call app works on a tablet without a
   SIM) or set an alarm a minute ahead. Expected: the book pauses when it rings; after you
   decline or end the call, or dismiss the alarm, it resumes by itself, a few seconds
   earlier than where it stopped (smart rewind: 5 s after a pause under a minute, 10 s
   under ten minutes).
2. Pause during the call: let a call ring, press play then pause in Golpo, end the call.
   Expected: the book stays paused.
3. Unplug headphones: play through wired headphones, pull them out. Expected: it pauses
   at once, nothing plays from the speaker, and plugging them back in does not resume.
   Repeat with a Bluetooth headset by switching the headset off.
4. Another app starts audio: start music in another app (YouTube Music, Spotify).
   Expected: the book pauses and stays paused after the music stops.
5. Short sound: have a notification sound play (send yourself a message). Expected: the
   book gets quieter for the sound and returns to normal volume without pausing.
6. Mixing off (the default): start music in another app, then play a book. Expected: the
   music stops.
7. Mixing on: there is no switch yet (settings screen, task 3.10); when it exists, turn it
   on, start music, then play a book. Expected: both play (the music may get quieter on
   Android), and starting the music again does not pause the book. A call still pauses it.

### Headset and Bluetooth buttons (2.5; not yet verified on a device)

On-device behaviour is unverified: the policy is tested with a fake clock only.
With a headset or Bluetooth earbuds connected:

1. Single press: with a book playing, press the headset button once. Expected: it
   pauses about half a second after the press (the press window is 400 ms); press
   again and it plays.
2. Double press: press twice quickly while playing. Expected: it moves to the next
   chapter and keeps playing, without pausing first. Three quick presses go to the
   previous chapter.
3. Bluetooth next and previous keys (earbud long press, car stereo, remote): Expected:
   next and previous chapter, at once.
4. No book loaded: after the app was started and a book played, stop it from the
   notification (Stop), then press play on the headset. Expected: the most recently
   listened book starts. With a fresh install and nothing ever played nothing happens.
   Starting after Android killed the app is in the next section.

### Restore after the app was killed (2.8; owner-run, not yet verified on a device)

Only tested with fakes on the Mac: the Android path below has never run on a device. Use
a book with chapters, and note its position before each kill. `adb` is
`~/Library/Android/sdk/platform-tools/adb`.

When a notification is left to press: pausing keeps the media notification (it can then
be swiped away), and if Android later kills the paused app in the background the
notification stays behind. `adb shell am kill me.nafiulis.golpo` does the same kill as
Android does under memory pressure (it only kills an app that is in the background).
These leave nothing to press: swiping the paused notification away, swiping Golpo away
from recents while paused (both stop the service and remove the notification),
"Force stop" in Settings (removes the app's notifications), and a crash while playing (a
playing notification belongs to the service and goes with the process).

1. Notification after a kill: play a book for a minute at 1.5x, pause from the
   notification at a position you note (say 10:00), press Home, then run
   `adb shell am kill me.nafiulis.golpo` and check it is gone with
   `adb shell pidof me.nafiulis.golpo` (no output). The notification is still shown.
   Press its play button. Expected: within a few seconds the book plays from about
   10:00 (a few seconds earlier if more than 10 seconds passed: smart rewind) at 1.5x,
   without the app opening, and the notification shows the playing state. Then open
   Golpo: the mini player shows the same book playing.
2. Headset after a kill: repeat the kill, then press play (or the single button) on a
   Bluetooth or wired headset instead. Expected: the same as step 1. If nothing happens,
   note whether the notification was still shown.
3. Reopen after a kill: pause at a noted position, kill as above, then open Golpo from
   the launcher. Expected: the mini player shows the book at that position, paused
   (play icon), and nothing plays until you tap play. On iOS this is the only restore
   (a killed iOS app gets no lock-screen or headset commands).
4. Sleep timer (once the sleep timer exists, 4.x): start a 15-minute timer, kill as
   above, open Golpo. Expected: the book is restored paused and no timer is running.
5. Deleted book: delete the last played book in the Library, kill as above and open
   Golpo. Expected: no mini player.

Please report for each step: whether a notification was there to press after the kill,
whether sound started and from which position and speed, how long it took, and anything
in `adb logcat | grep -i -E "audioservice|golpo|ForegroundService"` around the press (a
`ForegroundServiceStartNotAllowedException` would mean Android 12+ refused to start
playback from the background).

### Notification permission (2.7; not yet verified on a device)

On an Android 13 or later device:

1. Fresh install (uninstall first, so the permission is unset), add a book and play it.
   Expected: the system "Allow Golpo to send you notifications?" prompt appears once, and
   the book starts playing without waiting for your answer.
2. Tap Don't allow. Expected: audio keeps playing, also with the screen locked; pause,
   resume and skip from the lock screen still work.
3. Pause, close the app, open it and play again (also after "Force stop"). Expected: no
   prompt appears again.
4. Optional: clear the app data and reinstall once more, play and tap Allow. Expected: the
   media notification shows.

Please report: whether the prompt appeared exactly once, whether audio started before you
answered, and what the notification and lock screen showed after a denial.

### Output icon and label (2.6; not yet verified on a device)

Real route detection has only been tested with fakes. With a book open in the full-screen
player, look at the fourth control (bottom right) while you change the output:

1. Phone speaker only: the phone icon and "Phone". A screen reader says "Output: Phone".
2. Plug in wired headphones: the headphones icon and "Headphones"; unplug them and it
   goes back to the phone.
3. Connect Bluetooth headphones: the Bluetooth icon and "Bluetooth"; a screen reader says
   "Output: <device name>, Bluetooth". Note whether the name is the real one or missing
   (on Android 12 and later the name may be empty, because the Bluetooth permission is not
   requested yet; the label then says "Output: Bluetooth").

Please report what icon, text and spoken label each step showed, and how long the change
took after you plugged in or connected.

Please report: the file type, whether sound started, any gap between files, whether
pause, skip and resume worked, whether audio continued for the whole time with the screen
locked, what the notification and lock screen showed (title, author, chapter, cover, seek
bar, which buttons), and whether each of their buttons and a headset button worked.

## Troubleshooting

- "device ... is unauthorised": unlock the tablet and accept the "Allow USB debugging"
  prompt. If it does not appear, run `adb kill-server`, unplug and replug the cable, or in
  Developer options use "Revoke USB debugging authorizations" and connect again.
- "no device attached": check that USB debugging is on, the tablet is unlocked, and
  `adb devices` lists it. Try another USB port.
- Nothing listed at all, or the tablet only charges: the cable is probably charge-only.
  Use a cable that supports data. If a USB mode notification appears on the tablet, choose
  file transfer (MTP).
- "several devices attached": unplug the others, or choose one with
  `ANDROID_SERIAL=<serial> make install-android` (serials come from `adb devices`).
- "Android SDK not found" or "adb not found": install the SDK platform-tools, or set
  `ANDROID_HOME` to the SDK folder.
- The install is refused or the app does not appear: read the message `adb install` printed,
  and check `adb logcat` for the launch.
