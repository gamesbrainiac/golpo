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
3. Without the Bluetooth permissions (the build does not request them until
   task 7.13): expect the system output switcher to open instead of a silent
   move (API 34 and later: the system output dialog; API 33: the media output
   panel; API 26 to 32: the legacy router move, else the Bluetooth settings).
   The Play on sheet closes when the switcher opens. Pick the speaker there and
   check playback continues without pausing.
4. Unplug test: switch off the headphones. Expect playback pauses (a real
   disconnect), and does not resume when they reconnect.

Record the Android version, the headphones and which way each step went
(moved, system switcher, failed).
