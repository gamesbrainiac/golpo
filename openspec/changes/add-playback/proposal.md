# Proposal

## Why

Golpo has a library but cannot yet play anything. Listening is the product: users expect BookPlayer-level behaviour (resume, smart rewind, speed, sleep timer, bookmarks, lock-screen controls) from day one, and later changes (plugin downloads, streaming while downloading) depend on a stable playback engine and player UI.

## What Changes

- Add a playback engine in `packages/golpo_core/` that plays a book as one continuous timeline across files, with chapters, skip intervals, speed 0.5x-4x, volume boost, smart rewind, queue and auto-play next, and reliable position persistence.
- Add background playback, audio focus and interruption handling, lock screen / notification media controls, headset and Bluetooth buttons, output route observation and restore after process death.
- Add the full-screen player and mini player from the mockups, with accessible controls and landscape and small-screen layouts.
- Add a sleep timer (presets, custom, end of chapter, fade-out, shake or tap to extend, auto-activate window).
- Add bookmarks (manual and automatic), with list, jump, edit, delete and export.
- Add audio output selection: output kind icons, a "Play on" picker, route switching, and remote playback to Cast and AirPlay speakers with local file serving for Cast.
- Allow playing a book that is still downloading once its first chapter file is complete.
- Implement `PlaybackStore` and the library side of `BookSource` over the library, the playback settings and queue screens, library tap and resume wiring, landscape sheets, and backup sections for bookmarks and playback settings.

Out of scope: CarPlay, Android Auto, watch and home-screen widgets (a later change); the library, import, book model and persistence of books (`add-library`); plugin runtime, search and downloading itself (`add-plugin-runtime`, `add-search-and-downloads`); cloud sync of position; podcasts; equalizer and silence trimming; casting video or any non-audio content; multi-room grouping of speakers; Cast receiver apps for other platforms.

## Capabilities

### New Capabilities
- `playback-engine`: transport, timeline, chapters, speed, smart rewind, queue, position persistence and error handling.
- `playback-background`: background audio, interruptions, media session controls, routes and process-death restore.
- `player-ui`: full-screen player, mini player, accessibility and adaptive layout.
- `sleep-timer`: timed and chapter-based stop with fade-out and extension.
- `bookmarks`: manual and automatic bookmarks and their management.
- `audio-output`: supported outputs, output indicator, "Play on" picker, route switching, Cast and AirPlay remote playback, permissions and errors.

### Modified Capabilities

None.

## Impact

- New: `packages/golpo_core/lib/playback/`, `app/lib/features/player/`, `app/lib/features/sleep_timer/`, `app/lib/features/bookmarks/`, `app/android/` and `app/ios/` audio session configuration, `features/playback-engine/` `app/lib/features/audio_output/`, `app/lib/platform/cast/` and the other feature directories including `features/audio-output/`.
- Depends on `add-library` for books, files, chapters, duration, saved position, folders and the settings store; adds Drift tables for bookmarks and playback settings.
- New dependencies: just_audio, audio_service, audio_session, a shake-detection plugin, the Google Cast SDK for Android (none on iOS) and a Dart HTTP server for local file serving.
- Requires device or emulator audio for manual checks; automated tests use a fake audio backend.
