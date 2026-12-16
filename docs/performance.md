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
