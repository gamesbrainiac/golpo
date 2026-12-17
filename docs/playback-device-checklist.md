# Playback device checklist

Owner-run checks that only a device can show. Task 7.16 extends the output
section with wired, AirPods, AirPlay and Cast.

## Audio output: Android system output switcher (PLY-718)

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

## Audio output: Nearby devices permission (PLY-721)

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

## Background: Golpo's media card while mixing with other audio (PLY-605)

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

## Audio output: route kinds on a real device (PLY-705)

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
