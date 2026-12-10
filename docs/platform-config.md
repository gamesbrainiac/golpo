# Platform configuration

Native configuration for background audio (task PLY-202). Configured for `audio_service` 0.18.19 and `just_audio` 0.10.6 (both declared in `app/pubspec.yaml`). The just_audio backend is `app/lib/platform/audio/just_audio_backend.dart` (PLY-113); the audio_service handler is `app/lib/platform/audio/golpo_audio_handler.dart` (PLY-203). Asserted by `app/test/platform/config_assertions_test.dart`.

## Declared

| Where | Entry | Why | Required by |
|---|---|---|---|
| Android manifest | `FOREGROUND_SERVICE` | Foreground playback service | audio_service |
| Android manifest | `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Mandatory for the `mediaPlayback` service type on API 34+ | audio_service |
| Android manifest | `WAKE_LOCK` | Keep the CPU awake while playing | audio_service, just_audio |
| Android manifest | `POST_NOTIFICATIONS` | Media notification on API 33+; requested at runtime at the first play by `MainActivity` (method channel `me.nafiulis.golpo/notification_permission`, task 2.7; no plugin) | playback notification |
| Android manifest | `<service com.ryanheise.audioservice.AudioService>` with `foregroundServiceType="mediaPlayback"`, `exported="true"`, `MediaBrowserService` intent filter | Media session and foreground service | audio_service |
| Android manifest | `<receiver ...MediaButtonReceiver>` with `MEDIA_BUTTON` filter, exported | Headset and Bluetooth buttons | audio_service |
| `MainActivity.kt` | extends `AudioServiceActivity` | UI and service share one Flutter engine | audio_service |
| `res/drawable/ic_stat_golpo.xml` | White headphones vector | Status bar icon of the playback notification (task 2.3) | `AudioServiceConfig.androidNotificationIcon` |
| `res/drawable/ic_action_add_bookmark.xml`, `res/drawable/ic_action_bookmark_added.xml` | White vectors, no theme attributes: a bookmark with a plus, and with a check mark for a few seconds after a bookmark was added | The Add bookmark custom action of the media notification (task 2.11) | `golpo_audio_handler.dart` (`addBookmarkIcon`, `bookmarkAddedIcon`) |
| `res/raw/keep.xml` | `tools:keep` of `ic_stat_golpo`, both bookmark icons and `audio_service_*` | audio_service looks these drawables up by name at run time, so the release resource shrinker must keep them | release builds |
| `build.gradle.kts` | `minSdk = 26` | Project minimum | config.yaml |
| iOS `Info.plist` | `UIBackgroundModes` = `audio` | Keep playing in the background and with the screen locked | audio_service, just_audio |
| iOS project | deployment target 16.1 | Project minimum | config.yaml |

The audio session (iOS category `playback`, mode `spokenAudio`; Android usage media, content speech) is set from Dart with `audio_session` 0.2.4 at the first load (`app/lib/platform/audio/spoken_audio_session.dart`), not natively. AirPlay needs no key.

## Media notification (task 2.3)

Set from Dart in `app/lib/platform/audio/audio_service_setup.dart` (`playbackServiceConfig`), not in the manifest. `AudioService.init` runs lazily, never before the first frame: when the last book is restored after the first frame (PLY-208), else at the first book played. A media button or notification press that starts a killed app is queued by audio_service until `init` and kept by the handler until the engine is attached, so it needs no change to the manifest (the existing `MediaButtonReceiver` and the `MediaBrowserService` filter of `AudioService` are what deliver it).

| Setting | Value | Why |
|---|---|---|
| Channel id | `me.nafiulis.golpo.playback` | Never change it: Android keeps a channel's settings per id |
| Channel name / description | "Playback" / "Shows the book that is playing, with play, pause and skip controls" | What the user sees in the system notification settings |
| Importance | low (audio_service's choice) | No sound, no pop-up |
| `androidStopForegroundOnPause` | true | Foreground service only while playing; the paused notification can be swiped away (which stops the session) |
| `androidNotificationOngoing` | false | Required with the line above |
| Small icon | `drawable/ic_stat_golpo` | See the table above |
| Artwork | `file:` URI of the stored cover, else a generated default (`default_artwork_v1.png` in the app support directory), downscaled to 512 x 512 | audio_service reads `file:` art directly |
| Rewind / forward intervals | the engine's skip intervals at registration | iOS uses them as the skip buttons' labels |

No manifest value or permission changed in task 2.3.

### Content and actions (task 2.11)

No manifest change and no permission. The activity stays `singleTop`, which is what lets a tap on the notification reach the running activity (`onNewIntent`, reported by audio_service as `AudioService.notificationClicked`) instead of stacking a second one.

| What | Where it comes from | Notes |
|---|---|---|
| First line | `MediaItem.displayTitle` = book title | The system uses the display fields before artist and album |
| Second line | `MediaItem.displaySubtitle` = "Chapter N · Author" (chapter number only for books with more than one chapter, author only when known) | Built in `golpo_core` (`mediaSessionSubtitle`) |
| Cover | `MediaItem.artUri` | As before: stored cover or the default artwork |
| Seek bar | `MediaItem.duration` (current chapter, or the book without chapters), playback position, `MediaAction.seek` | As before |
| Output | `MediaItem.displayDescription` = "Output: Buds, Bluetooth" and extras `outputKind`, `outputDescription`; Android only | The output switcher chip on Android 13 and later is drawn by the system from the active route; an app cannot set its icon |
| Actions | previous chapter, rewind, play or pause, forward, next chapter; then Add bookmark as a custom action | Android 13 and later show previous, play or pause and next in fixed slots and the custom actions (rewind, forward, bookmark, in that order) in the remaining ones, so with all five buttons the bookmark has no slot on the media card; before Android 13 a custom action is not a notification button at all |
| Add bookmark | `PlaybackState` custom action `addBookmark` -> `GolpoAudioHandler.customAction` -> `BookmarkService.add` | Works in the background and with no activity; the icon switches to the check mark for 3 seconds |
| Tap | `PendingIntent` of audio_service to `MainActivity` with action `com.ryanheise.audioservice.NOTIFICATION_CLICK` | Dart opens the player in `notification_taps.dart` |

## Plugin secure storage (PLG-307)

`host.secureStorage` (design D6) is stored with `flutter_secure_storage` 11.2.0 (pinned in `app/pubspec.yaml`; Android code and Google Tink 1.23.0 inside it, iOS through `flutter_secure_storage_darwin` 0.4.3). The adapter is `app/lib/platform/secure_storage/flutter_secure_key_value_store.dart`; the service, namespacing and quota are in `packages/golpo_plugin_host/lib/src/services/secure_storage_service.dart`. No permission is added: the package's Android manifest is empty.

| Platform | Where | Setting | Why |
|---|---|---|---|
| iOS | Keychain, generic passwords, service `me.nafiulis.golpo.secure-storage` | `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecAttrSynchronizable` false | Readable by background plugin work after the first unlock; never synced to iCloud Keychain; never restored to another device |
| Android | `shared_prefs/FlutterSecureStorage.xml` (AES-GCM values), `FlutterSecureKeyStorage.xml` (the AES key wrapped by a non-exportable Android Keystore RSA key), `FlutterSecureStorageConfiguration*.xml` | `resetOnError: false`, default file names, no biometrics | The package default would delete every stored item after one error |
| Android manifest | `<application android:fullBackupContent="@xml/backup_rules" android:dataExtractionRules="@xml/data_extraction_rules">` | Both files exclude the four files above (Auto Backup on Android 11 and lower; cloud backup and device-to-device transfer on 12 and higher). Only excludes are listed, so all other app data is backed up as before (audio and covers are task LIB-119) | Values never leave the device; a restored wrapped key could not be unwrapped on new hardware anyway |

Asserted by `app/test/platform/config_assertions_test.dart` (backup rules) and `app/test/platform/secure_storage/flutter_secure_key_value_store_test.dart` (options). Not observable without a device: that the keychain items really carry the accessibility class and are absent after restoring a backup to another device, that `adb shell bmgr backupnow` and a device-to-device transfer leave the `FlutterSecureStorage*.xml` files out, and how the keychain behaves before the first unlock after a restart (expected: `rate-limited` reason `secure-storage-locked`).

iOS keeps keychain items when the app is deleted. Plugin management must therefore call `PluginSecureStorageService.deleteForPlugin` before every fresh install of a plugin id (not only on removal), so a new plugin never inherits an old one's tokens.

## Plugin sign-in (PLG-408)

`host.auth.openSignIn` (design D7). Code: `app/lib/features/plugins/sign_in/`; packages and their review: `docs/third-party-native.md`.

| Platform | Where | Entry | Why |
|---|---|---|---|
| Android | manifest | `INTERNET` | The sign-in web view (and plugin traffic) in release builds |
| Android | manifest | `<activity com.linusu.flutter_web_auth_2.CallbackActivity>` exported, `VIEW`/`BROWSABLE`, `<data scheme="${golpoCallbackScheme}" host="callback">` | A Custom Tab returns the callback to the app. Only the flavour's own scheme: `golpo-plugin` when the build passes `GOLPO_STORE_SAFE=true`, else `golpo-open-plugin` (`build.gradle.kts` reads the Flutter tool's `dart-defines`), so two installed flavours never receive each other's callbacks. Chrome's Auth Tab, used when available, returns the callback without the intent filter |
| Android | `src/debug/` only | `network_security_config.xml`: cleartext to `127.0.0.1` | The sign-in integration test's loopback login page; release and profile builds allow no cleartext |
| Android | `MainActivity.kt` / `SignInStore.kt` | channel `me.nafiulis.golpo/sign_in_store` | Wipes the WebView cookies, web storage and cache; reads named cookies (`HttpOnly` included) |
| iOS | `AppDelegate.swift` | same channel | Wipes every data type of `WKWebsiteDataStore.default()`; reads cookies with attributes |
| iOS | `Info.plist` | no `CFBundleURLTypes` (deliberately) | `ASWebAuthenticationSession` and the in-app web view intercept the callback scheme themselves; registering it would let any web page or app open Golpo with a forged callback |

Known platform limits: another Android app can declare the same custom scheme and, if the user picks it, receive a Custom Tab redirect (plugins must use OAuth `state` and PKCE; the host API document says so). On iOS the app cannot close an `ASWebAuthenticationSession` sheet itself, so a sign-in that times out or is cancelled by the host ends its call at once but the system sheet stays until the user closes it (its result is discarded). `webview_flutter` offers no non-persistent data store, so the sheet wipes the app's default web store before and after every sign-in instead; if the app is killed while a sheet is open, that sheet's cookies stay on disk until the next sheet wipes them first.

## Deliberately absent

`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE` (use the system file picker), `RECORD_AUDIO`, any location permission, `SYSTEM_ALERT_WINDOW`. No Bluetooth or local-network iOS usage strings yet (Cast is a later task).

## Open items for later tasks

- `INTERNET` is declared in the main manifest since PLG-408 (sign-in). Still open for the task that first streams or caches audio: cleartext handling for just_audio's localhost proxy in release builds (`network_security_config`; the debug-only one allows `127.0.0.1` for tests) and the iOS `NSAppTransportSecurity` setting.
- Android 12+ may refuse to start a foreground service from the background. With `androidStopForegroundOnPause` the service leaves the foreground on pause; resuming from the notification, the lock screen or a headset is allowed because it comes through the media session. Resuming after the process was killed is task 2.8.
