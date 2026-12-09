# Platform configuration

Native configuration for background audio (task PLY-202). Configured for `audio_service` 0.18.19 and `just_audio` 0.10.6 (both declared in `app/pubspec.yaml`). The just_audio backend is `app/lib/platform/audio/just_audio_backend.dart` (PLY-113); the audio_service handler is task 2.3. Asserted by `app/test/platform/config_assertions_test.dart`.

## Declared

| Where | Entry | Why | Required by |
|---|---|---|---|
| Android manifest | `FOREGROUND_SERVICE` | Foreground playback service | audio_service |
| Android manifest | `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Mandatory for the `mediaPlayback` service type on API 34+ | audio_service |
| Android manifest | `WAKE_LOCK` | Keep the CPU awake while playing | audio_service, just_audio |
| Android manifest | `POST_NOTIFICATIONS` | Media notification on API 33+; requested at runtime by a later task | playback notification |
| Android manifest | `<service com.ryanheise.audioservice.AudioService>` with `foregroundServiceType="mediaPlayback"`, `exported="true"`, `MediaBrowserService` intent filter | Media session and foreground service | audio_service |
| Android manifest | `<receiver ...MediaButtonReceiver>` with `MEDIA_BUTTON` filter, exported | Headset and Bluetooth buttons | audio_service |
| `MainActivity.kt` | extends `AudioServiceActivity` | UI and service share one Flutter engine | audio_service |
| `build.gradle.kts` | `minSdk = 26` | Project minimum | config.yaml |
| iOS `Info.plist` | `UIBackgroundModes` = `audio` | Keep playing in the background and with the screen locked | audio_service, just_audio |
| iOS project | deployment target 16.1 | Project minimum | config.yaml |

The audio session (iOS category `playback`, mode `spokenAudio`; Android usage media, content speech) is set from Dart with `audio_session` 0.2.4 at the first load (`app/lib/platform/audio/spoken_audio_session.dart`), not natively. AirPlay needs no key.

## Deliberately absent

`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE` (use the system file picker), `RECORD_AUDIO`, any location permission, `SYSTEM_ALERT_WINDOW`. No Bluetooth or local-network iOS usage strings yet (Cast is a later task).

## Open items for later tasks

- `INTERNET` is not declared in the main manifest (Flutter adds it to debug builds only). Release builds need it for any network audio or plugin traffic; add it, plus cleartext handling for just_audio's localhost proxy (`network_security_config`) and the iOS `NSAppTransportSecurity` setting, in the task that first streams or caches audio.
- Android 12+ may refuse to restart the foreground service from the background; handle through `AudioServiceConfig` in task 2.3.
