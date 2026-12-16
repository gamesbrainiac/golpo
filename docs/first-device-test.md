# First device test: Samsung Galaxy Tab S8 (SM-X700)

This is the first time Golpo runs on a real tablet. Almost everything below has only been
tested on the Mac with fakes, so some steps may fail. That is the point: every failure you
record becomes a board task.

Plan on 45 to 60 minutes. Sections 16 and 17 are optional and add about 10 minutes.

How to read the tables:

- Every row is one action with one expected result. Fill in **Result** with `Pass`, `Fail`
  or `Blocked` (could not do it because an earlier step failed) and use **Notes** for
  anything you saw.
- Labels in quotes ("Add books") are the exact texts in the app. A text marked
  **expected:** is what the code should do but has never been seen on a device; those are
  the likeliest places for a surprise.
- Step numbers are unique in this document. Quote them when you report a problem.
- Do not report anything listed under "Known gaps" at the end.

## Before you start

### What to have ready

- The tablet, charged to at least 50 percent, and a USB-C cable that carries data, not only
  power.
- The Mac with the toolchain from `make setup` (FVM and the Android SDK, by default at
  `~/Library/Android/sdk`).
- Audio files copied onto the tablet (for example into Downloads):
  - one `.m4b` with chapters (at least 4 chapters, an hour or more is best, ideally with a
    cover and an author tag);
  - one plain `.mp3` without chapters;
  - optional: a second `.m4b` or `.mp3`, so you can test two books and a sort order.
  - You cannot test a book made of a folder of files: folder import is not available on
    Android yet (see Known gaps), so every file you pick becomes its own book.
- Headphones: wired (USB-C or adapter) and/or Bluetooth. Bluetooth is needed for sections 11
  and 13; wired is a bonus.
- A second app that plays sound (YouTube Music, Spotify or a browser video) and a way to
  ring the tablet (a video-call app or an alarm), for section 13.

### Enable USB debugging on the tablet

1. Open Settings > About tablet > Software information.
2. Tap Build number seven times. Enter the lock screen PIN if asked. A message says
   Developer mode has been turned on.
3. Go back to Settings. Open the new Developer options entry and turn on USB debugging.
4. Plug the tablet into the Mac. On the tablet accept "Allow USB debugging?" (tick "Always
   allow from this computer").

### Commands

`adb` is not on your PATH by default; the repo scripts add it themselves. For your own
`adb` commands in a terminal, run this once per terminal:

```
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"
adb devices
```

The tablet must be listed with the state `device`.

From the repo root, on the commit you want to test:

```
git status --short          # should print nothing (a clean tree)
git rev-parse --short HEAD  # write this hash in the results summary at the end
make setup
make install-android
```

`make install-android` builds the **debug** APK (`flutter build apk --debug`), installs it
with `adb install -r` on the one attached device, launches Golpo and checks the process is
running. The first build can take several minutes. It refuses to continue (with a message)
when no device, an unauthorised device or more than one device is attached; with two devices
use `ANDROID_SERIAL=<serial> make install-android`.

For hot reload during development use `make run-android` instead (not for this test).

Note on the debug build: it runs on the Dart JIT with assertions, so it starts slower and can
stutter more than a release build. Do not judge speed from it; section 17 measures the
real cold start with a profile build.

### Confirm the installed build is the commit you think

The app shows a version number, not a commit hash, so tie the install to the commit like this:

```
git rev-parse --short HEAD
adb shell dumpsys package me.nafiulis.golpo | grep -E "versionName|lastUpdateTime"
```

Write the hash and the `lastUpdateTime` in the results summary. `lastUpdateTime` must be a few
minutes ago (the install you just did). If you rebuild during the test, note the new hash and
the first step you re-ran.

### Fresh install

To see the notification permission prompt (step 4.3) the app must never have been installed
before. Start with a clean slate:

```
adb uninstall me.nafiulis.golpo   # ok to print "Failure ... not installed"
make install-android
```

## 1. Install and first launch

| Step | Action                                                                                      | Expected result                                                                                                                                        | Result | Notes |
| ---- | ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ | ----- |
| 1.1  | Run the "Fresh install" commands above.                                                     | `make install-android` ends with `OK: me.nafiulis.golpo running on SM-X700 (<serial>), pid <number>`.                                                  | pass   |       |
| 1.2  | Look at the tablet.                                                                         | Golpo is open on the Library tab with the title "Library" and the message "Your library is empty".                                                     | pass   |       |
| 1.3  | Look at the navigation (in portrait a bar at the bottom).                                   | Four destinations: Library, Search, Downloads, Settings. No mini player yet.                                                                           | pass   |       |
| 1.4  | Open Search, then Downloads, then come back to Library.                                     | Search says "Search for audiobooks"; Downloads says "No downloads yet"; both are placeholders and neither crashes.                                     | pass   |       |
| 1.5  | Open Settings.                                                                              | Sections "Appearance" (Theme: System, Dark, Light), "Playback" (row "Playback settings") and "About" (Version row shows the version and build number). | pass   |       |
| 1.6  | Switch Theme to Light, then back to Dark or System.                                         | The whole app changes theme at once and keeps the choice after you leave and return.                                                                   | pass   |       |
| 1.7  | Run `adb shell dumpsys package me.nafiulis.golpo \| grep -E "versionName\|lastUpdateTime"`. | A recent `lastUpdateTime`. Hash and time are noted in the summary.                                                                                     | pass   |       |

## 2. Import files from the tablet

On Android the "Add books" button opens the system file picker straight away (the files or
folder chooser only appears on desktop). The picker copies each file into Golpo's private
storage, so the originals are untouched and Golpo does not need a storage permission.

| Step | Action                                                                                    | Expected result                                                                                                                                        | Result | Notes   |
| ---- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ | ------- |
| 2.1  | In Library, tap the "+" button (tooltip "Add books"), top right.                          | The Android document picker opens with the title "Choose audio files".                                                                                 | pass   |  Slow   |
| 2.2  | Navigate to your audio files and pick the m4b. Confirm.                                   | A progress sheet "Importing books" opens with the file name, a bar, a percentage and "0 of 1 file done" (or similar), and buttons "Hide" and "Cancel". | pass   |         |
| 2.3  | Watch until it ends.                                                                      | The sheet closes; a snack bar says "1 book imported"; the book is in the list.                                                                         | pass   |         |
| 2.4  | Look at the new row.                                                                      | Cover (or a placeholder), title, author (if tagged) and "New". A "more" button (three dots) at the right.                                              | pass   |         |
| 2.5  | Tap "+" again and pick the mp3 and, if you have it, a second book at once (multi-select). | Both are imported; the snack bar says "2 books imported" (or one per import). Each file is its own book.                                               | pass   |         |
| 2.6  | Start another import of the m4b again (same file).                                        | A dialog "Already in your library" with "Skip", "Keep both", "Replace", "Apply to all remaining duplicates" and "Cancel import".                       | pass   |         |
| 2.7  | Tap "Skip".                                                                               | An "Import finished" dialog lists "Skipped duplicates"; tap "Done" and the library has no new book.                                                    | pass   |         |
| 2.8  | Start an import and tap "Hide" while it runs (use the biggest file).                      | The sheet goes away, a progress line "Importing… N%" shows under the Library header; tapping it reopens the sheet.                                     | pass   |         |
| 2.9  | Start an import and tap "Cancel".                                                         | It stops ("Cancelling…"); the summary dialog says what was not imported. No half-imported book is left in the list.                                    | pass   |         |
| 2.10 | Optional: pick a file that is not audio (a PDF or a photo).                               | An "Import finished" dialog says "Could not import: 1" and lists the file under "Files that could not be imported". Nothing is added.                  | pass   |         |

## 3. Library in portrait and landscape

Hold the tablet upright (portrait) for 3.1 to 3.8, then turn it for 3.9 onwards. If the
tablet does not rotate, turn auto-rotate on in the quick settings.

| Step | Action                                                                           | Expected result                                                                                                                                                   | Result | Notes |
| ---- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 3.1  | In portrait, look at the Library.                                                | The books are in a list, probably **expected:** two columns on this tablet. Navigation is a bar at the bottom. No "Continue listening" card (nothing played yet). | pass   |       |
| 3.2  | Tap the sort button (the sort icon, tooltip "Sort: Manual order") in the header. | A menu with a check on the current entry: "Title", "Author", "Recently played", "Recently added", "Manual order".                                                 | pass   |       |
| 3.3  | Choose "Title".                                                                  | The list is ordered by title; the tooltip now reads "Sort: Title".                                                                                                | pass   |       |
| 3.4  | Choose "Recently added".                                                         | The most recently imported book is first.                                                                                                                         | pass   |       |
| 3.5  | Close the app from recents, reopen it.                                           | The chosen sort is still "Recently added".                                                                                                                        | pass   |       |
| 3.6  | Tap the three dots on a row (tooltip "Actions for <title>").                     | A small menu with one entry: "Delete". Do not choose it yet; tap outside to close.                                                                                | pass   |       |
| 3.7  | Tap the row body (title or cover), not the three dots.                           | The full-screen player opens (section 4). Close it with the down arrow at the top left.                                                                           | pass   |       |
| 3.8  | Scroll the list if you have many books; look at the title and author text.       | Nothing is cut off badly; long titles end with an ellipsis.                                                                                                       | pass   |       |
| 3.9  | Rotate to landscape.                                                             | The bottom bar becomes a navigation rail on the left; the list changes to **expected:** three columns; no overflow stripes or clipped rows.                       | pass   |       |
| 3.10 | In landscape, open the sort menu and the row actions menu.                       | Both open fully on screen and are usable.                                                                                                                         | pass   |       |
| 3.11 | Rotate back to portrait.                                                         | Back to the bar and two columns; the sort and scroll position are kept.                                                                                           | pass   |       |

## 4. Play

The first play on a fresh install is when Android 13 or later asks to allow notifications.

| Step | Action                                                          | Expected result                                                                                                                                                                               | Result | Notes |
| ---- | --------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 4.1  | Turn the media volume up. Tap the m4b's row in Library.         | The full-screen player slides up. It shows the cover, title, author, a chapter button, a scrubber, five transport buttons and a row of four controls.                                         |  pass  |       |
| 4.2  | Listen.                                                         | Sound starts within a second or two from the tablet speaker; the elapsed time counts up.                                                                                                      |  pass  |       |
| 4.3  | Note the system prompt.                                         | **expected:** the system asks "Allow Golpo to send you notifications?" once, and the book starts playing without waiting for your answer. Record whether the sound began before you answered. |  pass  |       |
| 4.4  | Tap "Allow" (the denial path is step 15.10, at the end).        | Audio keeps playing. A "Golpo" media notification appears.                                                                                                                                    |  pass  |       |
| 4.5  | Tap the Pause button (the large round one).                     | Sound stops; the button shows the play arrow and its tooltip reads "Play".                                                                                                                    |  pass  |       |
| 4.6  | Tap Play.                                                       | Sound resumes. After a pause longer than 10 seconds it restarts a few seconds earlier (smart rewind: 5 s after under a minute, 10 s after under ten minutes).                                 |  pass  |       |
| 4.7  | Tap the down arrow at the top left ("Close player").            | The player closes and you are back on the Library; the mini player is above the bottom bar with cover, title, chapter, play/pause and skip forward, and a thin progress line.                 |  pass  |       |
| 4.8  | Tap the mini player's cover and text.                           | The full-screen player opens again.                                                                                                                                                           |  pass  |       |
| 4.9  | Close the player. Swipe up on the mini player.                  | It opens the full-screen player like a tap.                                                                                                                                                   |  pass  |       |
| 4.10 | In the mini player tap Pause, then Play, then skip forward.     | Play/pause and skip forward work and never open the player.                                                                                                                                   |  pass  |       |
| 4.11 | With the player open, swipe down from the cover or empty space. | The player closes. **Risk:** if the player body can scroll, a vertical drag may scroll it instead; if so use the down arrow and note which area did not work.                                 |  pass  |       |
| 4.12 | With the player open, use the Android back gesture.             | The player closes.                                                                                                                                                                            |  pass  |       |
| 4.13 | Back in Library, look at the top.                               | A "Continue listening" card with the book, its percentage, how much is left ("N min left") and a resume button (tooltip "Resume <title>").                                                    |  pass  |       |
| 4.14 | Tap the other book (the mp3) in the list.                       | The first book stops, the new one starts, the mini player shows the new title.                                                                                                                |  pass  |       |
| 4.15 | Tap the first book again.                                       | It resumes where you left it, a few seconds earlier.                                                                                                                                          |  pass  |       |
| 4.16 | Pause. Tap the resume button on the continue card.              | The card shows the most recently played unfinished book; the button starts it and opens the player.                                                                                           |  pass  |       |
| 4.17 | Pause, close the app from recents, open it and play again.      | No notification prompt appears again.                                                                                                                                                         |  pass  |       |

## 5. Chapters

Use the m4b with chapters. A book with no chapters (the mp3) must not show a chapter button.

| Step | Action                                                                                                   | Expected result                                                                                                                                           | Result | Notes |
| ---- | -------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 5.1  | Open the m4b in the player. Look under the author.                                                       | A chapter button with the current chapter's title and a down chevron, so the file's chapters were read at import. For the mp3 there is no chapter button. | pass   |       |
| 5.2  | Tap the chapter button.                                                                                  | A sheet "Chapters" lists the chapters: number, title and "Starts H:MM:SS". The current chapter is highlighted and roughly centred.                        | pass   |       |
| 5.3  | Tap a chapter further on.                                                                                | The sheet closes and playback is at the start of that chapter. The chapter button shows the new title.                                                    | pass   |       |
| 5.4  | Tap "Next chapter" (the skip-next button, right end of the transport row).                               | It jumps to the start of the next chapter; the chapter button updates.                                                                                    | pass   |       |
| 5.5  | Play more than 3 seconds into a chapter, then tap "Previous chapter".                                    | It goes back to the start of this chapter. Tapping it again within 3 seconds of the start goes to the previous chapter.                                   | pass   |       |
| 5.6  | Go to the last chapter.                                                                                  | "Next chapter" is disabled (greyed out).                                                                                                                  | pass   |       |
| 5.7  | Open the mp3 in the player.                                                                              | "Previous chapter" and "Next chapter" are disabled; no chapter button.                                                                                    | pass   |       |
| 5.8  | In the m4b, let a chapter end by itself (jump to 10 seconds before the end with the scrubber, step 8.3). | It continues into the next chapter with no gap or click, and the chapter button updates.                                                                  | pass   |       |
| 5.9  | Pause, open the chapter sheet and tap a chapter.                                                         | **expected:** it jumps there and starts playing (the code resumes playback after a jump from the sheet). Record what happens.                             | pass   |       |

## 6. Speed

| Step | Action                                                                                                    | Expected result                                                                                                                                                                                                  | Result | Notes |
| ---- | --------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 6.1  | In the player, look at the first of the four controls under the transport row.                            | A speed icon with the current speed, for example "1.0×" (labels are "Speed, 1.0 times"). The other three are "Sleep", "Bookmarks" and the output (for example "Phone"); see Known gaps for what they do.         | pass   |       |
| 6.2  | Tap the speed control.                                                                                    | A sheet "Playback speed" with the big current value, a slider from 0.5× to 4.0×, preset buttons (0.75×, 1.0×, 1.25×, 1.5×, 1.75×, 2.0×, 2.5×, 3.0×) and the buttons "Use for this book" and "Use for all books". | pass   |       |
| 6.3  | Tap the 1.5× preset.                                                                                      | The voice speeds up at once, with no restart and with normal pitch (not chipmunk). The big value reads "1.5×".                                                                                                   | pass   |       |
| 6.4  | Drag the slider to about 2.0×, then to 0.75×.                                                             | Speed follows in small steps (0.05); the sound stays clear.                                                                                                                                                      | pass   |       |
| 6.5  | Tap "Use for this book".                                                                                  | The sheet closes; the speed control now reads the chosen speed; the scrubber's remaining times shorten accordingly.                                                                                              | pass   |       |
| 6.6  | Switch to the other book.                                                                                 | It plays at its own speed (1.0×), not the first book's.                                                                                                                                                          | pass   |       |
| 6.7  | Back in the first book, open the sheet, choose 1.25× and tap "Use for all books".                         | Sheet closes.                                                                                                                                                                                                    | pass   |       |
| 6.8  | Open a book that never had its own speed (import one more file, or use the mp3 if you did not change it). | **expected:** it plays at 1.25×.                                                                                                                                                                                 | pass   |       |
| 6.9  | Close the app from recents and reopen it, open the first book.                                            | The book's own speed is kept.                                                                                                                                                                                    | pass   |       |

## 7. Skip

Defaults are 15 seconds back and 30 seconds forward. The number is drawn inside each skip
icon.

| Step | Action                                             | Expected result                                                                | Result | Notes |
| ---- | -------------------------------------------------- | ------------------------------------------------------------------------------ | ------ | ----- |
| 7.1  | Note the elapsed time. Tap "Skip back 15 seconds". | The position moves back by 15 seconds (to the start if less). Sound continues. | pass   |       |
| 7.2  | Tap "Skip forward 30 seconds".                     | The position moves forward by 30 seconds.                                      | pass   |       |
| 7.3  | Tap skip forward several times quickly.            | Each tap adds 30 seconds; nothing freezes.                                     | pass   |       |
| 7.4  | Skip forward across a chapter boundary.            | Continues in the next chapter; the chapter button updates.                     | pass   |       |
| 7.5  | With the book paused, tap skip back.               | The position changes and it stays paused.                                      | pass   |       |

## 8. Scrub

The scrubber covers the current chapter (the whole book if there are no chapters). Left of the
bar is the elapsed time in the chapter, right is the time left in the chapter at the current
speed ("-12:30"), and under it "<time> left in book".

| Step | Action                                                         | Expected result                                                                                                           | Result | Notes |
| ---- | -------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 8.1  | Put a finger on the bar and drag slowly right without lifting. | The bar and the two times preview the target as you move; the audio keeps playing from the old position until you let go. |  pass  |       |
| 8.2  | Lift the finger.                                               | One seek to the previewed position, with no jump back to the old position and no long silence.                            |  pass  |       |
| 8.3  | Tap once on the bar at about 90 percent.                       | It seeks to that point directly (tap-to-seek).                                                                            |  pass  |       |
| 8.4  | Drag, then slide the finger far off the bar and release.       | It still seeks to the target (or cancels cleanly); no stuck preview.                                                      |  pass  |       |
| 8.6  | Check the book remaining time after a scrub.                   | "left in book" changes by the amount you moved (at the current speed).                                                    |  pass  |       |
| 8.7  | Scrub in the mp3 (no chapters).                                | The bar spans the whole file; the times read the whole file.                                                              |  pass  |       |

## 9. Playback settings

Open Settings > "Playback settings". The screen is titled "Playback" and has a back arrow
(tooltip "Back").

| Step | Action                                                         | Expected result                                                                                                                                                                                                | Result | Notes |
| ---- | -------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 9.1  | Open it.                                                       | Headings "Skipping" (rows "Skip back" 15 seconds, "Skip forward" 30 seconds), "Smart rewind" (a switch and a table), "Playing" ("Auto-play next book", "Mix with other audio", and on Android "Volume boost"). |  pass  |       |
| 9.2  | Tap "Skip back" and choose 20 seconds.                         | A list (5 to 90 seconds) with the current value checked; the row now shows 20 seconds.                                                                                                                         |  pass  |       |
| 9.3  | Tap "Skip forward" and choose 45 seconds.                      | The row shows 45 seconds.                                                                                                                                                                                      |  pass  |       |
| 9.4  | Go back to the player.                                         | The skip buttons are labelled "Skip back 20 seconds" and "Skip forward 45 seconds" and show 20 and 45 in the icons; each moves by that amount. The mini player's skip icon shows 45.                           |  pass  |       |
| 9.5  | Turn "Smart rewind" off; pause for 30 seconds; play.           | It resumes exactly where it stopped. Turn it back on and repeat: it steps back (the table says: under 10 s no rewind, under 1 min 5 s, under 10 min 10 s, under 1 h 15 s, longer 30 s).                        |  pass  |       |
| 9.6  | Look at "Auto-play next book".                                 | The switch toggles and keeps its state, but **it does nothing yet** (known gap). Do not test it further.                                                                                                       |  pass  |       |
| 9.7  | Optional: turn on "Volume boost" and play a quiet recording.   | It gets louder; turn it off and it returns. Report if it distorts or crashes.                                                                                                                                  |  pass  |       |
| 9.8  | Close the app from recents and reopen; open Playback settings. | Every choice you made is still there. Set skip back to 15 and forward to 30 again before you continue.                                                                                                         |  pass  |       |

## 10. Background audio

| Step | Action                                                                                  | Expected result                                                                                     | Result | Notes |
| ---- | --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | ------ | ----- |
| 10.1 | Play the m4b. Press Home.                                                               | Audio continues. The notification shade has a "Golpo" media card (details in section 11).           | pass   |       |
| 10.2 | Open another app (the browser, Settings) for a minute.                                  | Audio continues without breaks.                                                                     | pass   |       |
| 10.3 | Press the power button to turn the screen off. Wait at least two minutes (set a timer). | Audio continues the whole time.                                                                     | pass   |       |
| 10.4 | Wake the tablet.                                                                        | It is still playing; the elapsed time advanced by about the time you waited.                        | pass   |       |
| 10.5 | Open Golpo again from the launcher.                                                     | It opens where you left it; the mini player (or player) shows the right position and playing state. | pass   |       |
| 10.6 | Pause from the app, lock the screen for 5 minutes, unlock.                              | Still paused, same position; the media card is still there.                                         | pass   |       |

## 11. Media notification and lock screen

This is drawn by Android (One UI), not by Golpo, so it is the most likely place to differ from
the plan. Use the multi-chapter m4b with cover and author, then the mp3. Pull the notification
shade down and expand the Golpo media card.

| Step  | Action                                                                                                                                    | Expected result                                                                                                                                                                                               | Result |    Notes   |
| ----- | ----------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ---------- |
| 11.1  | Read the card's text.                                                                                                                     | First line: the book title. Second line: `Chapter N · Author` (middle dot), for example `Chapter 3 · Bram Stoker`. Write down exactly what you see.                                                           | pass   |            |
| 11.2  | Cross into the next chapter (or tap Next chapter in the app).                                                                             | The line goes to N+1 within about a second; the seek bar restarts for the new chapter.                                                                                                                        | pass   |            |
| 11.3  | Look at the picture.                                                                                                                      | The book's cover; for a book without a cover a gold "G" on dark blue.                                                                                                                                         | pass   |            |
| 11.4  | Look at the buttons and where each is.                                                                                                    | **expected:** previous chapter, skip back, play/pause, skip forward, next chapter on the expanded card. Android may show fewer; note exactly which you see.                                                   | pass   |            |
| 11.5  | Tap play/pause on the card.                                                                                                               | The book pauses/plays; the app's button follows.                                                                                                                                                              | pass   |            |
| 11.6  | Tap skip back and skip forward on the card.                                                                                               | The position moves by your settings (15 and 30). Touch and hold or use TalkBack: labels "Skip back 15 seconds", "Skip forward 30 seconds".                                                                    | pass   |            |
| 11.7  | Tap next chapter and previous chapter on the card.                                                                                        | Chapter changes; text on the card updates.                                                                                                                                                                    | pass   |            |
| 11.8  | Drag the card's seek bar.                                                                                                                 | Playback moves within the current chapter; the bar covers the chapter, not the whole book.                                                                                                                    | pass   |            |
| 11.9  | Look for the "Add bookmark" button (a bookmark with a plus). **Risk:** on Android 13 and later with all five buttons it may have no slot. | Record whether it is visible and where. Not seeing it is a known Android limit.                                                                                                                               | fail   | No bookmark button|
| 11.10 | If you can see it, tap it.                                                                                                                | The icon changes to a bookmark with a check for about 3 seconds, then back. Playback never pauses. (The bookmarks list is not built, so you cannot see the saved bookmark; only the icon and no error count.) | pass   |            |
| 11.11 | Open the mp3 (no chapters).                                                                                                               | The card shows only skip back, play/pause and skip forward (and maybe the bookmark); the second line is the author alone, or empty if none.                                                                   | pass   |            |
| 11.12 | Pause from the card, then swipe the notification away.                                                                                    | The notification disappears and the audio stays stopped.                                                                                                                                                      | pass   |            |
| 11.13 | Press play in the app, press Home, lock the tablet.                                                                                       | The lock screen shows the same media card; play/pause and skip work from it.                                                                                                                                  | pass   |            |
| 11.14 | Press Home, tap the card body (not a button).                                                                                             | Golpo comes to the front on the full-screen player of that book, not the Library. One back press leaves the player.                                                                                           | pass   |            |
| 11.15 | With the player open, pull down the shade and tap the card body again.                                                                    | Nothing stacks: one back press still leaves the player.                                                                                                                                                       | pass   |            |
| 11.16 | Lock the tablet while playing, wake it, tap the card body.                                                                                | After unlocking, Golpo shows the full-screen player.                                                                                                                                                          | pass   |            |
| 11.17 | Swipe Golpo away from recents while playing.                                                                                              | Sound and the notification continue. Pause from the notification and swipe it away: sound stays stopped.                                                                                                      | pass   |            |
| 11.18 | Note the Android and One UI version (Settings > About tablet > Software information).                                                     | Written into the results summary.                                                                                                                                                                             | pass   |            |

### Notes for section 11 by tester

Everything is working as expected. One UI version is 8.0, on Android 16. Media card does not have a bookmark button.

## 12. Rotate while playing

| Step | Action                                                                            | Expected result                                                                                                                                                                 | Result | Notes |
| ---- | --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 12.1 | Open the m4b in the full-screen player in portrait and play. Rotate to landscape. | Audio does not stop or stutter. The cover moves to the left; the title, chapter button, scrubber, transport and four controls are in a column on the right. Nothing is clipped. | pass   |       |
| 12.2 | In landscape tap Pause, skip, the chapter button and the speed control.           | All work; sheets open and close properly.                                                                                                                                       | pass   |       |
| 12.3 | In landscape, scroll the right column if it scrolls.                              | Everything is reachable, including the four controls.                                                                                                                           | pass   |       |
| 12.4 | Rotate back to portrait while a sheet (speed or chapters) is open.                | The sheet stays open or closes cleanly; the app does not crash.                                                                                                                 | pass   |       |
| 12.5 | Rotate while dragging the scrubber.                                               | No crash; the position is sensible afterwards.                                                                                                                                  | pass   |       |
| 12.6 | Rotate back and forth five times quickly.                                         | Playback continues without gaps; the elapsed time is still correct.                                                                                                             | pass   |       |
| 12.7 | Close the player in landscape.                                                    | The Library shows the rail on the left and the mini player at the bottom of the content.                                                                                        | pass   |       |
| 12.8 | In landscape, swipe down on the player (cover or empty area).                     | The player closes. **Risk:** a scrolling body may take the drag; the down arrow always works.                                                                                   | pass   |       |

## 13. Interruptions and headphones

### Output indicator and headphones

The fourth control of the player row shows the audio output.

| Step | Action                                                         | Expected result                                                                                                                                                                                                                                                                  | Result | Notes |
| ---- | -------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 13.1 | With the speaker only, look at the fourth control.             | A phone icon and "Phone".                                                                                                                                                                                                                                                        | pass   |       |
| 13.2 | Connect wired headphones (if you have them).                   | The icon changes to headphones, text "Headphones", within a couple of seconds. Unplug: back to "Phone".                                                                                                                                                                          | pass   |       |
| 13.3 | Connect Bluetooth headphones and play.                         | The Bluetooth icon and text "Bluetooth". The spoken label would be "Output: <name>, Bluetooth"; **expected:** the name may be empty on Android 12 and later because Golpo does not ask for the Bluetooth permission, so the label may be just "Output: Bluetooth". Record which. | pass   |       |
| 13.4 | Pull down the media card with Bluetooth connected.             | On Android 13 and later the system output chip shows the device name (drawn by Android, Golpo cannot set it). Record what it shows.                                                                                                                                              | pass   |       |
| 13.5 | Tap the output control.                                        | Nothing happens yet (known gap: there is no output picker).                                                                                                                                                                                                                      | pass   |       |
| 13.6 | Switch Bluetooth off or unplug wired headphones while playing. | The book **pauses at once** and nothing plays from the speaker. Plugging in again does not resume.                                                                                                                                                                               | pass   |       |
| 13.7 | Connect Bluetooth, pause in the app, tap play on the card.     | Plays through the headphones.                                                                                                                                                                                                                                                    | pass   |       |

### Headset buttons

| Step  | Action                                                                            | Expected result                                                                                 | Result | Notes |
| ----- | --------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- | ------ | ----- |
| 13.8  | With headphones that have a button, press it once while playing.                  | It pauses about half a second after the press (the press window is 400 ms). Press again: plays. | pass   |       |
| 13.9  | Press twice quickly while playing.                                                | It moves to the next chapter and keeps playing without pausing first.                           | pass   |       |
| 13.10 | Press three times quickly.                                                        | It goes to the previous chapter.                                                                | pass   |       |
| 13.11 | Use the next and previous keys (long press on earbuds, a car stereo or a remote). | Next and previous chapter at once.                                                              | fail   |       |

#### Notes from Tester

Long press invokes google gemini.

### Other apps and calls

| Step  | Action                                                                                          | Expected result                                                                                                                                  | Result | Notes |
| ----- | ----------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ------ | ----- |
| 13.12 | Play the book. Start a call or an alarm that rings.                                             | The book pauses when it rings. After you decline or dismiss, it resumes by itself, a few seconds earlier (smart rewind).                         | pass   |       |
| 13.13 | Let a call ring, press play then pause in Golpo, end the call.                                  | The book stays paused.                                                                                                                           | pass   |       |
| 13.14 | Play the book. Start music in another app.                                                      | The book pauses and stays paused after the music stops.                                                                                          | pass   |       |
| 13.15 | While the book plays, make a notification sound (message yourself).                             | The book gets quieter for the sound and returns to normal volume, without pausing.                                                               | pass   |       |
| 13.16 | "Mix with other audio" is off (default). Start music in another app, then play the book.        | The music stops.                                                                                                                                 | pass   |       |
| 13.17 | Turn "Mix with other audio" on (Settings > Playback settings). Start music, then play the book. | Both play (the music may get quieter). Starting the music again does not pause the book. A call still pauses it. Turn the switch off afterwards. | pass   |       |

#### Notes from Tester

Everything works as expected. However, I tested it with the "Mix with other audio" turned on and what happened is that the audio card did not come back even when the other audio was paused.

## 14. Resume after closing the app, and after the app is killed

Use the m4b with chapters at a speed of 1.5×, so you can check position, chapter and speed
come back.

First, the plain case.

| Step | Action                                                                                                                             | Expected result                                                                                                       | Result | Notes |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 14.1 | Play the m4b at 1.5× to a chapter past the first. Pause at a noted time (say 10:00 into chapter 3). Swipe Golpo away from recents. | The notification (if shown) goes away.                                                                                | pass   |       |
| 14.2 | Open Golpo again.                                                                                                                  | The mini player shows the same book at the noted position, **paused** (play icon); nothing plays by itself.           | pass   |       |
| 14.3 | Tap play.                                                                                                                          | It plays from about the noted position (a few seconds earlier because of smart rewind) at 1.5×; the chapter is right. | pass   |       |
| 14.4 | Let it play for a minute, then swipe Golpo from recents **while playing**.                                                         | Sound and the notification continue.                                                                                  | pass   |       |
| 14.5 | Pause from the notification, then open Golpo.                                                                                      | Paused at the right position.                                                                                         | pass   |       |

Then, killing the process the way Android does under memory pressure. `am kill` only kills a
background app, so always press Home first.

| Step  | Action                                                                                                                                                          | Expected result                                                                                                                                                                                                                                                                                                | Result | Notes |
| ----- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 14.6  | Play at 1.5×, pause from the notification at a noted position, press Home. Run `adb shell am kill me.nafiulis.golpo`, then `adb shell pidof me.nafiulis.golpo`. | `pidof` prints nothing (process is gone). Record whether the media notification is still shown.                                                                                                                                                                                                                |  pass  |       |
| 14.7  | If the notification is still there, tap its play button.                                                                                                        | **expected:** within a few seconds the book plays from about the noted position (a few seconds earlier after a pause over 10 s) at 1.5×, without the app opening, and the notification shows the playing state. **Risk:** Android 12 and later may refuse to start the foreground service from the background. |  pass  |       |
| 14.8  | Open Golpo after 14.7.                                                                                                                                          | The mini player shows the same book playing.                                                                                                                                                                                                                                                                   |  pass  |       |
| 14.9  | Pause, repeat the kill (14.6), then press play on a Bluetooth or wired headset button instead.                                                                  | The same as 14.7. If nothing happens, note whether the notification was still shown.                                                                                                                                                                                                                           |  pass  |       |
| 14.10 | Pause at a noted position, kill (14.6), then open Golpo from the launcher.                                                                                      | Mini player with the book at that position, paused. Nothing plays until you tap play.                                                                                                                                                                                                                          |  pass  |       |
| 14.11 | Pause, kill, then tap the **body** of the notification.                                                                                                         | Golpo opens on the full-screen player at the saved position, paused. If it opens on the Library instead, note it (the likeliest case to need a fix).                                                                                                                                                           |  fail  |       |
| 14.12 | Right after a failed 14.7 or 14.9, run `adb logcat -d \| grep -i -E "ForegroundServiceStartNotAllowed\|audioservice\|golpo"`.                                   | No `ForegroundServiceStartNotAllowedException`. If it appears, Android 12+ refused. Attach the lines to your report.                                                                                                                                                                                           |  pass  |       |
| 14.13 | Do this after step 15.8: play a book, delete it (15.8), kill as in 14.6, open Golpo.                                                                            | No mini player, no stale notification. (Mark Blocked if you skipped it.)                                                                                                                                                                                                                                       |  pass  |       |

Things that leave no notification to press (not bugs): swiping the paused notification away,
swiping Golpo away from recents while paused, "Force stop" in Settings, and a crash while
playing.

#### Notes from Tester

One thing to note here is that when bluetooth is connected, it is not possible to switch back to speaker on the tablet from within Golpo.
It is only possible to change back to speaker from bluetooth from the media card in the notification area.
Pressing "Bluetooth" to try and change to speaker doesn't do anything. Long-pressing doesn't do anything other than provide a tool-tip.

During 14.11, pausing, and the killing golpo caused the notification to go away.


## 15. Missing files and delete

Imported books live under `files/Books/<id>/` in Golpo's private storage. On a debug build you
can reach them with `run-as`. **expected:** these commands work; if not, uninstall is not
needed, just report it.

```
adb shell run-as me.nafiulis.golpo find files/Books -type f
```

| Step  | Action                                                                                                                                                                                                                     | Expected result                                                                                                                                                                                  | Result | Notes |
| ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ | ----- |
| 15.1  | Import one more, different audio file and remember its title. Delete its audio with `adb shell run-as me.nafiulis.golpo rm files/Books/<id>/<file>` (path from the `find` output). Close Golpo from recents and reopen it. | **expected:** the row shows "File missing" (the check runs in the background when the Library opens). If not, step 15.2 still checks on tap.                                                     |  pass  |       |
| 15.2  | Tap the row.                                                                                                                                                                                                               | A dialog "File missing" says the audio files are not on this device any more and your place is kept; buttons "Find the file", "Remove from library", "Cancel". The player does not open.         |  pass  |       |
| 15.3  | Tap the three dots on that row.                                                                                                                                                                                            | The menu offers "Find the file" and "Remove from library" instead of "Delete".                                                                                                                   |  pass  |       |
| 15.4  | Choose "Find the file" and pick the original file again.                                                                                                                                                                   | A "Copying" step, then "Reconnected" text; the row is playable again and plays from the kept position. (If the file differs a "Use this file?" dialog appears.)                                  |  pass  |       |
| 15.5  | Make a book missing again and tap "Remove from library".                                                                                                                                                                   | A confirmation "Delete book "<title>"?" ("Cancel" / "Delete") that says its audio files are deleted. Confirm. The row disappears.                                                                |  pass  |       |
| 15.6  | On a healthy book, tap the three dots and "Delete". Read the dialog.                                                                                                                                                       | "Delete book "<title>"?" with text that this deletes its audio files from this device, your place and bookmarks go too, and this cannot be undone. Buttons "Cancel" (focused) and "Delete".      |  pass  |       |
| 15.7  | Tap "Cancel".                                                                                                                                                                                                              | Nothing changes.                                                                                                                                                                                 |  pass  |       |
| 15.8  | Delete the book that is playing (confirm).                                                                                                                                                                                 | Playback stops, the mini player disappears, the media notification goes, the row is gone, the continue card moves to another book or disappears.                                                 |  pass  |       |
| 15.9  | `adb shell run-as me.nafiulis.golpo find files/Books -type f`                                                                                                                                                              | The deleted book's files are gone from storage.                                                                                                                                                  |  pass  |       |
| 15.10 | Optional, do this last (it wipes the library): run the "Fresh install" commands, import a book, play and tap "Don't allow" on the prompt.                                                                                  | Audio keeps playing, also with the screen locked; pause, resume and skip from the lock screen still work. Pause, close the app, open it and play again (also after Force stop): no prompt again. |  pass  |       |

### Notes from Tester

File operations work as expected but are very slow. The main issue is that there is no "working" dialog or message. The + button on the top right just greys out and the user doesn't get much feedback.

## 16. Accessibility quick check (optional)

| Step | Action                                                                                                                                         | Expected result                                                                                                                                                                                                                 | Result | Notes |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ----- |
| 16.1 | Turn on TalkBack (Settings > Accessibility). In Library swipe through a row.                                                                   | Each row is read as one item: title, author, status ("not started", "N percent played", "finished"); the three dots read "Actions for <title>".                                                                                 | pass   |       |
| 16.2 | Open the player and swipe through it.                                                                                                          | Controls are read with their labels: "Close player", "Previous chapter", "Skip back 15 seconds", "Pause" or "Play", "Skip forward 30 seconds", "Next chapter", "Speed, 1.0 times", "Sleep timer", "Bookmarks", "Output: Phone". | pass   |       |
| 16.3 | Focus the scrubber and swipe up and down.                                                                                                      | It reads "Position" with the elapsed time and moves in steps.                                                                                                                                                                   | pass   |       |
| 16.4 | Change a chapter or the speed.                                                                                                                 | The new chapter or speed is announced.                                                                                                                                                                                          | pass   |       |
| 16.5 | Turn TalkBack off. Set Settings > Display > Font size to the largest and the display size to large. Open the player in portrait and landscape. | Nothing is cut off or overlapping; the four controls may rearrange into two by two; the body scrolls if needed.                                                                                                                 | pass   |       |
| 16.6 | Reset the font and display size.                                                                                                               | Normal again.                                                                                                                                                                                                                   | pass   |       |

## 17. Cold-start benchmark (optional)

The budget is 2000 ms from launch to the first drawn frame, measured on this tablet with a
**profile** build (not the debug build you have been using). Keep the tablet idle, charged and
cool.

```
make bench-cold-start
```

This builds the profile APK (several minutes), installs it, force-stops and cold-starts the
app, drops the first (warm-up) run and prints each run, the median and the maximum. It exits
non-zero when the median is over 2000 ms. For more runs: `make bench-cold-start ARGS="--runs 10"`.
It replaces the debug build on the tablet; run `make install-android` again afterwards if you
want the debug build back.

| Step | Action                                                                                       | Expected result                                                      | Result | Notes |
| ---- | -------------------------------------------------------------------------------------------- | -------------------------------------------------------------------- | ------ | ----- |
| 17.1 | Run `make bench-cold-start`.                                                                 | It prints `TotalTime` for each run and a median at or under 2000 ms. |        |       |
| 17.2 | Write the median and maximum in the notes and in the Results table of `docs/performance.md`. | A row for the SM-X700 with the numbers.                              |        |       |

## Known gaps, do not report

These are not built yet (checked against the code). They are expected to be missing or inert.

- Sleep timer: the "Sleep" control in the player does nothing when tapped.
- Bookmarks list or sheet: the "Bookmarks" control does nothing when tapped; the Add bookmark
  button of the media card (if it appears) saves a bookmark you cannot see yet.
- Audio output picker: the output control only shows the route; tapping it does nothing.
- Auto-play next book and any queue: the "Auto-play next book" switch is saved but is not used,
  and a book that ends does not start another.
- Folder import on Android: "Add books" opens the file picker directly. A folder of files
  cannot be imported as one book, so a multi-file book cannot be tested. Also no folders
  in the Library, no watched folder.
- Multi-select, bulk actions, drag-to-reorder for "Manual order", and moving books between
  folders.
- Search, Downloads and plugins: the Search and Downloads tabs are placeholders; there are
  no plugins, sources or companion texts.
- iOS: nothing in this document applies to iOS.
- The app does not show a commit hash. Use the `lastUpdateTime` check in "Before you start".

## How to report

For each step that is `Fail` (or a surprising `Pass`), collect:

1. The step number and what happened versus the expected result, in one or two sentences.
2. A screenshot or a short screen recording. With the tablet connected:

   ```
   adb exec-out screencap -p > shot-<step>.png
   adb shell screenrecord --time-limit 30 /sdcard/rec-<step>.mp4
   adb pull /sdcard/rec-<step>.mp4
   ```

   (Stop the recording with Ctrl-C if it is shorter than the limit, then pull.)

3. The log from just after the failure (clear it first with `adb logcat -c` before the step
   if you can reproduce it):

   ```
   adb logcat -d --pid=$(adb shell pidof me.nafiulis.golpo) > log-<step>.txt
   adb logcat -d | grep -i -E "me.nafiulis.golpo|flutter|audioservice|ForegroundService" > log-<step>-filtered.txt
   ```

   (`--pid` only works while the app is running. After a kill use the second command.)

4. For crashes, the lines starting `FATAL EXCEPTION` or `E/flutter` and the lines after them.

Send those to the lead. The lead turns each failed step into a board task (title with the step
number, expected versus actual, attachments) and ticks the owner-results item of PLY-603 once
the table and summary below are filled in.

## Results summary (fill in)

| Item                                       | Value                           |
| ------------------------------------------ | ------------------------------- |
| Date                                       |                                 |
| Tested by                                  |                                 |
| Tablet model                               | Samsung Galaxy Tab S8 (SM-X700) |
| Android version                            |                                 |
| One UI version                             |                                 |
| Commit hash (`git rev-parse --short HEAD`) |                                 |
| APK `lastUpdateTime`                       |                                 |
| Build                                      | debug (profile for section 17)  |
| Headphones used                            |                                 |
| Pass count                                 |                                 |
| Fail count                                 |                                 |
| Blocked count                              |                                 |
| Not run (optional sections skipped)        |                                 |
| Cold-start median / max (ms)               |                                 |
| Main impressions                           |                                 |

## Troubleshooting

- "device ... is unauthorised": unlock the tablet and accept the "Allow USB debugging" prompt.
  If it does not appear, run `adb kill-server`, unplug and replug the cable, or in Developer
  options use "Revoke USB debugging authorizations" and connect again.
- "no device attached": check that USB debugging is on, the tablet is unlocked, and
  `adb devices` lists it. Try another USB port.
- Nothing listed at all, or the tablet only charges: the cable is probably charge-only. Use a
  cable that carries data. If a USB mode notification appears on the tablet, choose file
  transfer (MTP).
- "several devices attached": unplug the others, or choose one with
  `ANDROID_SERIAL=<serial> make install-android` (serials come from `adb devices`).
- "Android SDK not found" or "adb not found": install the SDK platform-tools, or set
  `ANDROID_HOME` to the SDK folder (the scripts also look in `~/Library/Android/sdk` and
  `~/Android/Sdk`).
- The install is refused or the app does not appear: read the message `adb install` printed,
  and check `adb logcat` for the launch. An install over a build signed with a different key
  fails; run `adb uninstall me.nafiulis.golpo` and install again.
- `adb: command not found` in your own terminal: run the `export PATH=...` line from "Before
  you start".
- The notification prompt never appears: Android 12 and earlier do not ask. On Android 13 and
  later, if you already answered, Settings > Apps > Golpo > Notifications changes it, or
  uninstall and reinstall.
- `run-as` says the package is not debuggable: you installed a profile or release build. Run
  `make install-android` for the debug build.
- The picker does not show your files: use the "hamburger" menu of the picker to switch to
  Downloads or Internal storage, or copy the files again over USB (MTP).
- The tablet does not rotate: turn on auto-rotate in the quick settings.
- The app is slow or stutters: this is a debug build. Judge speed only from section 17.
