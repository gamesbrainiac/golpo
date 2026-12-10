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
7. Lock the screen while it plays, wait a minute, unlock.

What to expect until the background task lands (audio_service handler, task 2.3, with
the media notification and lock-screen controls in 2.11 and 2.12):

- There is no media notification and no lock-screen or headset controls yet.
- With the screen off, audio is played by the app without a foreground service. It
  usually keeps playing for a while, but Android may stop or freeze the app after some
  minutes in the background, especially with battery optimisation on. Treat background
  playback as unsupported for now; note what happened.
- Swiping Golpo away from recents stops the sound. The position is saved every 5 seconds
  of listening and when the app goes to the background, so reopening and tapping the book
  continues close to where it stopped.
- Phone calls, another app starting music, and unplugging headphones pause playback
  (just_audio's built-in handling; task 2.4 replaces it). After a call it resumes by itself.
- If a file is missing or cannot be decoded the bar shows a one-line error with Retry
  (and Skip file when a later file exists).

Please report: the file type, whether sound started, any gap between files, whether
pause, skip and resume worked, and how long audio continued with the screen locked.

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
