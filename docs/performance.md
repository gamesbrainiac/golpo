# Performance

## Cold start

The app-shell spec says Golpo must be interactive within 2 seconds of a cold start on the
reference device. The budget is 2000 ms.

### What is measured

`tools/bench/cold-start.sh` builds the profile-mode APK, installs it, then repeats this:

1. `adb shell am force-stop me.nafiulis.golpo`, so the next launch starts a new process.
2. `adb shell am start -W -n me.nafiulis.golpo/.MainActivity`, and read `TotalTime` and
   `WaitTime` from its output.

The first run is a warm-up and is dropped (disk caches and the first ART compile are not
representative). The script prints each measured run, the median and the maximum, and exits
non-zero when the **median** `TotalTime` is over the budget.

Why this proxy:

- `TotalTime` is the time from the launch request until the activity's first frame is
  drawn. It needs no code in the app and no tracing tools, so the same number is available
  to anyone with `adb`.
- Profile mode is compiled ahead of time like release, so its start matches what users get.
  A debug build runs on the Dart JIT with assertions and starts several times slower, so a
  debug number says nothing about the budget.
- The median of several runs is used because a single cold start varies by hundreds of
  milliseconds with background load.

Limits: `TotalTime` ends at the first drawn frame, not at the moment the screen accepts
input. For the Library empty state those are close together, but it is a proxy. It also
includes process creation, which depends on the device and its load. Use the same tablet
and keep it idle, charged and cool when comparing runs.

### Running it on the tablet

Set up the tablet and USB debugging as in [first-device-test.md](first-device-test.md), then
from the repo root:

```
make bench-cold-start
```

Options go through `ARGS`, for example `make bench-cold-start ARGS="--runs 10 --budget-ms 1500"`.
`--runs N` sets the measured runs (default 5, plus the discarded warm-up) and `--budget-ms`
the limit (default 2000). With no device, an unauthorised device or several devices, the
script stops with a message saying what to do; `ANDROID_SERIAL=<serial>` picks one of
several. The first run builds the profile APK, which can take several minutes.

`make test-tools-android` and `make test-tools-bench` run the script against a fake `adb`
with canned `am start -W` output; they check the median, budget and exit-code logic without
a device.

### How the startup test protects the budget

Only a device can time a cold start, so between measurements `app/test/startup_test.dart`
guards the cause of most regressions: work done before the first frame. The app's
`bootstrap()` (`app/lib/bootstrap.dart`) may await only two fast local reads, the stored
theme mode and the app version, each capped at 500 ms and run in parallel. The test fails
when startup:

- needs anything other than microtasks to finish (a `Future.delayed`, timer or I/O),
- creates an HTTP client, or writes to the preferences store,
- has `main` await anything besides `bootstrap` before `runApp`,
- leaves work pending at the first frame.

It also checks that a hung read falls back to the System theme and an Unknown version
instead of blocking the first frame.

The rule for later work: anything slow (opening the library database, loading plugins,
scanning the library, any network call) starts after the first frame, behind a loading
state.

The restore of the last book (PLY-208) follows the rule: it starts from a post-frame
callback of the first frame (`PlaybackRestoreHook`), nothing awaits it, and the startup
test checks that the playback engine is created only after the first frame. It adds no
time before the first frame; after it, it competes with the Library's first queries for a
few store reads, the book's load into the player and, when a book was restored, the
media session's `AudioService.init`.

### Results

| Date | Device | Build | Runs | Median (ms) | Max (ms) | Budget (ms) | Result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| - | Samsung Galaxy Tab S8 (SM-X700) | profile | 5 | 671 | 698 | 2000 | owner-run: not yet measured |

## Companion text reader

The text-reader spec (add-companion-texts, "Large-book performance") sets three budgets: the
first screen of a 5 MB text within 1 second on the reference device, scrolling at the display
refresh rate through a chapter of 100,000 words, and at most two chapters in memory. The
reference device is the same Samsung Galaxy Tab S8 as above.

### What the host test checks

`app/integration_test/text_reader_perf_test.dart` (run by `make test` and the gate through
`app/test/features/player/text/text_reader_perf_test.dart`; it is never run with
`flutter test integration_test/...`, which would take a connected tablet):

- **First screen.** A generated EPUB of 120 chapters and at least 5,000,000 bytes is linked
  through the real service. The conversion happens once, at link time, with progress; it is
  printed (`PERF ingest`) and is not under the 1 second budget. The budget applies to opening a
  book that is already linked: from `CompanionTextOpener.open` to a paragraph of the opening
  chapter on screen. It is measured for the first open by a new opener, the reopen by the same
  opener, and an open at a saved position in chapter 91, each three times, the best taken (the first sample of the process also pays the Dart JIT and is held to three times the budget only).
- **Scrolling.** One chapter of exactly 100,000 words (2,000 paragraphs) is dragged to its end,
  one frame per 240 pixels. The number of paragraphs built never passes 40 (the chapter holds
  2,000), which proves the list is lazy, and the frame times (build, layout and paint, after
  30 warm-up frames) have a median budget of 16.7 ms, a 90th percentile budget of 50 ms, and no frame may stall over 250 ms (the 99th percentile and the maximum are printed only: on a shared machine they swing from 6 to 76 ms and from 18 to 147 ms on identical code). The percentiles are printed (`PERF scroll`).
  The text scrolls under the frosted panel the player's controls stand on. What its blur costs
  the raster thread shows on a display only: the journey `text-scroll` of `make e2e-android`
  (`MODE=profile ONLY=text-scroll`) scrolls under the frosted and under a solid panel in turn,
  and then does the same with a library full of covers under the glass of the mini player.
- **Two chapters.** Jumps over the book and a scroll over three chapter boundaries never show
  more than two resident chapters in the reader's own accounting
  (`ReaderController.residentChapters`). Whole-process memory is not asserted.

Budgets are strict when the file runs alone; under the gate (`GOLPO_GATE=1`) they are five
times looser, and on CI they get the one 50 percent allowance of `budget()`.

What it does not show: it runs on the Dart JIT in debug mode, with no GPU raster and a fast
desktop CPU, so it catches an unbounded build, a layout of the whole chapter or a re-parse on
open, and it does not show that the tablet holds 60 or 120 frames per second. The operating
system's file cache is warm in the host test; a cold open after a restart of the tablet is
only measured on the device.

### Device step (owner-run)

Status: not run on a device yet.

1. Link an EPUB of 5 MB or more (a long public domain novel
   from Project Gutenberg) to a book. Wait for the conversion to finish.
2. Force-stop Golpo, open the book, switch to Text and time it with a screen recording (60 fps
   or more): from the tap on Text to the first paragraph. Expect under 1 second. Repeat 3 times
   (the first after a restart of the tablet) and write down the slowest.
3. On a chapter of 20,000 words or more, scroll to the end with fast flicks. Turn on Developer
   options, "Profile GPU rendering" as bars on screen, or `adb shell dumpsys gfxinfo
   me.nafiulis.golpo` after the run. Expect no bar over the 16 ms line and "Janky frames"
   under 1 percent.
4. Jump through the contents sheet to 10 chapters in any order, then read on over a chapter
   boundary. Expect no stutter at the boundary and no slow growth of the app's memory in
   `adb shell dumpsys meminfo me.nafiulis.golpo` (Dart heap roughly flat after the 10 jumps).

| Date | Device | Build | First screen (ms) | Slowest frame (ms) | Janky frames | Result |
| --- | --- | --- | --- | --- | --- | --- |
| - | Samsung Galaxy Tab S8 (SM-X700) | profile | - | - | - | owner-run: not yet measured |
