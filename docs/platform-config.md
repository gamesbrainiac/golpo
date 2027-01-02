# Platform configuration

Native configuration for background audio (task PLY-202). Configured for `audio_service` 0.18.19 and `just_audio` 0.10.6 (both declared in `app/pubspec.yaml`). The just_audio backend is `app/lib/platform/audio/just_audio_backend.dart` (PLY-113); the audio_service handler is `app/lib/platform/audio/golpo_audio_handler.dart` (PLY-203). Asserted by `app/test/platform/config_assertions_test.dart`.

## Declared

| Where | Entry | Why | Required by |
|---|---|---|---|
| Android manifest | `FOREGROUND_SERVICE` | Foreground playback service | audio_service |
| Android manifest | `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Mandatory for the `mediaPlayback` service type on API 34+ | audio_service |
| Android manifest | `WAKE_LOCK` | Keep the CPU awake while playing, and Wi-Fi while a Cast speaker plays a file this phone serves | audio_service, just_audio, `WifiLockHold.kt` |
| Android manifest | `POST_NOTIFICATIONS` | Media notification on API 33+; requested at runtime at the first play by `MainActivity` (method channel `me.nafiulis.golpo/notification_permission`, task 2.7; no plugin) | playback notification |
| Android manifest | `<service com.ryanheise.audioservice.AudioService>` with `foregroundServiceType="mediaPlayback"`, `exported="true"`, `MediaBrowserService` intent filter | Media session and foreground service | audio_service |
| Android manifest | `<receiver ...MediaButtonReceiver>` with `MEDIA_BUTTON` filter, exported | Headset and Bluetooth buttons | audio_service |
| `MainActivity.kt` | extends `AudioServiceActivity` | UI and service share one Flutter engine | audio_service |
| `res/drawable/ic_stat_golpo.xml` | White headphones vector | Status bar icon of the playback notification (task 2.3) | `AudioServiceConfig.androidNotificationIcon` |
| `res/drawable/ic_action_add_bookmark.xml`, `res/drawable/ic_action_bookmark_added.xml` | White vectors, no theme attributes: a bookmark with a plus, and with a check mark for a few seconds after a bookmark was added | The Add bookmark custom action of the media notification (task 2.11) | `golpo_audio_handler.dart` (`addBookmarkIcon`, `bookmarkAddedIcon`) |
| `res/raw/keep.xml` | `tools:keep` of `ic_stat_golpo`, both bookmark icons and `audio_service_*` | audio_service looks these drawables up by name at run time, so the release resource shrinker must keep them | release builds |
| `AndroidManifest.xml` | `RECORD_AUDIO`; the feature `android.hardware.microphone` not required; a query for `android.speech.RecognitionService` | Android demands the permission for on-device speech recognition of the book's own file. Asked for only from the switch, after an explanation. Without the second line Google Play would hide Golpo from devices without a microphone. See "Privacy declarations" below | `listening/ListeningChannel.kt` |
| `AndroidManifest.xml` | a query for `android.intent.action.TTS_SERVICE` | Android 11 and later hide the speech service from an app that does not name it; it reads a summary aloud (SUM-401), only with a voice that needs no network | `readaloud/ReadAloudChannel.kt` |
| `build.gradle.kts` | `minSdk = 26` | Project minimum | config.yaml |
| iOS `Info.plist` | `UIBackgroundModes` = `audio` | Keep playing in the background and with the screen locked | audio_service, just_audio |
| iOS `PrivacyInfo.xcprivacy` | free space `E174.1`, file dates `C617.1` and `3B52.1`, stored settings `CA92.1`; no tracking, no collected data | Apple's declaration for the app's own Swift code; add a reason when new code uses another listed function | the app itself; packages bring their own |
| iOS `Info.plist` | `NSSpeechRecognitionUsageDescription` ("Golpo turns a few seconds of your audiobook into words on this device to find your place in the text. It does not use the microphone."); no `NSMicrophoneUsageDescription` | The old speech recognition of iOS 16.1 to 18 ends the app at its question without this text. iOS 26 and later never show it. See "Privacy declarations" below | `app/ios/Runner/Listening/LegacySpeechEngine.swift` |
| iOS `Info.plist` | `NSLocalNetworkUsageDescription` ("Golpo connects to the AI server on your home network that you entered in Settings, to write summaries of your books."); both editions | iOS shows this text when Golpo first connects to an address in the home network, which happens only from "Test connection" and for a summary the user asked for (one made ahead of time waits until the server was reached that way). Never for audio outputs. The same text is in `tools/release/altstore/base.json` | `app/lib/features/settings/ai_server/ai_server_connection.dart` |
| iOS `LocalNetworkProbe.swift` | one TCP connection, on which no data is sent, to the AI server the listener entered (a Wi-Fi proxy may be used when a direct one fails) | Only after a failed connection to it: iOS says in no other way that the local network was refused ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). Not yet run on an iPhone (SUM-306) | `app/lib/platform/local_network/local_network_access.dart` |
| `QuietWorkChannel.kt`, `QuietWork` in `AppDelegate.swift` | no permission and no background mode of its own | Says whether the device charges and the network is unmetered (iOS: not expensive and not in Low Data Mode), for "Prepare while charging". Asked, never watched. Not yet run on an iPhone | `app/lib/platform/quiet_work/quiet_work_conditions.dart` |
| `src/localNetwork/AndroidManifest.xml`, added by `build.gradle.kts` | `ACCESS_LOCAL_NETWORK`, only in a build that targets API 37 or later; Golpo targets 36, so no build has it today | Android 17 wants it from such an app before it reaches the AI server in the home network, and wants an app with a lower target to leave it out ([Android](https://developer.android.com/privacy-and-security/local-network-permission)). Asked for after an explanation, from "Test connection" or a summary | `LocalNetworkPermissionChannel.kt` |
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
| Android manifest | `<application android:fullBackupContent="@xml/backup_rules" android:dataExtractionRules="@xml/data_extraction_rules">` | Both files exclude the four files above (Auto Backup on Android 11 and lower; cloud backup and device-to-device transfer on 12 and higher). Only excludes are listed, so all other app data is backed up (the database, settings and plugin bundles; see "Device backups" below) | Values never leave the device; a restored wrapped key could not be unwrapped on new hardware anyway |

Asserted by `app/test/platform/config_assertions_test.dart` (backup rules) and `app/test/platform/secure_storage/flutter_secure_key_value_store_test.dart` (options). Not observable without a device: that the keychain items really carry the accessibility class and are absent after restoring a backup to another device, that `adb shell bmgr backupnow` and a device-to-device transfer leave the `FlutterSecureStorage*.xml` files out, and how the keychain behaves before the first unlock after a restart (expected: `rate-limited` reason `secure-storage-locked`).

## Device backups: what is left out (LIB-119)

Design decision 16 of `add-library`: audio and covers are not carried by the platforms' own backups. Auto Backup has a 25 MB quota and one big library would fail the whole backup with the small important data in it. The same rule covers the other large or re-obtainable directories. All are under the storage root (`path_provider` application support: Android `files/`, iOS `Library/Application Support/`). The names come from `backupExcludedDirectories` (`app/lib/platform/storage/backup_exclusion.dart`), built from `ImportLayout`, `TextIngestLayout`, `downloadsDirectoryName`, `LibraryDeleter`, `speechDataDirectoryName` and `heardWordsDirectoryName`.

| Directory | Holds | Android domain | iOS directory | Left out? |
|---|---|---|---|---|
| `Books/` | copied audio | `file` | Application Support | yes |
| `Covers/` | cover images | `file` | Application Support | yes |
| `Texts/` | companion text originals and chapter cache | `file` | Application Support | yes |
| `Downloads/` | partial (`.part`) and staged files of both engines | `file` | Application Support | yes |
| `PendingDelete/` | markers of books whose files are still to be removed | `file` | Application Support | yes |
| `SpeechData/` | speech data of follow-the-audio, downloaded after a question | `file` | Application Support | yes |
| `HeardWords/` | the words heard for maps between audio and text that are not done, one file with a random name for each audio file; gone when the map is done | `file` | Application Support | yes (content of a book, not because of its size) |
| `golpo_library.sqlite` (and `-wal`, `-shm`) | the library database, settings, positions, plugin install records | `file` | Application Support | no (about 5 MB for 5,000 books) |
| `plugins/` | installed plugin bundles (the install rows are in the database, which would disagree with a restore that lacked the files) | `file` | Application Support | no (small) |
| `media/` | default artwork, redrawn when missing | `file` | Application Support | no (tiny) |
| `GolpoTransfer/journal.json` (iOS), `golpo-transfer-requests/` (Android) | download engine state | `no_backup` on Android | Application Support | no (small; Android never backs it up) |
| `LinkedBookmarks/` (iOS) | the bookmarks of linked files, useful on this device only (see "Linked files on iOS" below) | | Application Support | yes (`BookmarkStore.swift` flags it at every write) |
| `golpo-share/` | share-sheet temp files | `cache` | `tmp` | never backed up by the platform |
| watched folder | the user's own files | iOS: `Documents`; Android: a folder the user picked | | not touched (the user's files) |

- **Android.** `backup_rules.xml` (Auto Backup, 11 and lower) and both sections (`cloud-backup`, `device-transfer`) of `data_extraction_rules.xml` carry the same `<exclude domain="file" path="...">` lines, beside the secure-storage ones. Both flavours use these files (no flavour has its own `res/xml`). Device-to-device transfer leaves the audio out too: the design is silent, the database would point at missing files either way, and the library's own backup export never carries audio.
- **iOS.** There is no Info.plist key. `AppStorageRoot.resolve()` calls the channel `me.nafiulis.golpo/backup_exclusion` (`exclude`, Swift `BackupExclusion` in `AppDelegate.swift`) at every start; it creates each directory when missing and sets `isExcludedFromBackup`. The flag is lost when a directory is deleted and recreated, so it is applied at every launch, not only once. No code deletes these top-level directories today; `IoHeardWordFiles` deletes files in `HeardWords/`, never the directory.
- **Not covered.** iOS excludes only the directories that exist at start or are created by the call; the zip and text staging directories (`.golpo-zip-staging`, `.golpo-text-staging`) are transient and not flagged, on Android they are inside no excluded path either. Moving data is out of scope.

Asserted by `app/test/platform/backup_exclusion_test.dart` (both XML files, every section, the names against the Dart constants, and the iOS channel with a fake). Not observable without a device: that `bmgr` really leaves the paths out and that `isExcludedFromBackup` is set on the real directories (owner checks: `adb shell bmgr backupnow me.nafiulis.golpo` and `adb shell dumpsys backup` for Android; for iOS, check the Settings > iCloud > Manage Storage backup size, or read the resource value in a debug build).

iOS keeps keychain items when the app is deleted. Plugin management must therefore call `PluginSecureStorageService.deleteForPlugin` before every fresh install of a plugin id (not only on removal), so a new plugin never inherits an old one's tokens. The installer does this (`PluginInstaller.wipeLeftoverSecrets`, wired in `PluginHost`): it deletes the secure storage and the secret settings under the id before a fresh install writes anything, never before an update, and the install fails when they cannot be deleted.

The AI sources of the user (`golpo.ai-server.<id>.*`, and `golpo.ai-server.*` from before there were several) follow the same rule. Their install record is the setting `aiServer.record`, and their list is `aiServer.sources`, both in the library database, which goes with the app, and both in no backup. Without the record, `AiSourceKeeper` asks the storage for every key that begins with `golpo.ai-server.` and deletes them, the tokens first, before anything is read, sent or saved, and nothing can be saved while that fails. If the storage cannot list its keys, only the places that are always the same are deleted; the ids of the others are random, so nothing reads those items again. Asserted by `app/test/features/settings/ai_server/ai_sources_test.dart`.

## Linked files on iOS (LIB-230, LIB-231)

Design L11 of `add-library`: "Add books" links the chosen files and folders and plays them from where they are, as on Android. The switch is `iosLinkingEnabled` in `app/lib/platform/documents/ios_linking.dart`; off, an iPhone copies picked files and offers no folder. Books copied before stay copied, and "Find the file" copies for them.

| Part | Where | What it does |
|---|---|---|
| Picker | `app/ios/Runner/Documents/DocumentPicker.swift`, channel `me.nafiulis.golpo/document_picker` | `UIDocumentPickerViewController` with `asCopy: false`. The `file_picker` package always copies picked files on iOS, so it is not used for this |
| Access | `LinkedDocuments.swift`, `DocumentsChannel.swift`, channel `me.nafiulis.golpo/documents` | The calls Android answers (`persistedGrants`, `stat`, `listTree`, `open`, ...). Access to a file is begun for one call, or from `open` or `hold` to `close`, and always ended |
| Playing | `app/lib/platform/audio/linked_files_player.dart`, call `hold` | AVPlayer opens files, not `bookmark:` addresses, so the player gets each file's path at the moment a book is loaded |
| Bookmarks | `BookmarkStore.swift`, `Library/Application Support/LinkedBookmarks/<id>.plist` | One entry per picked file or folder. The library stores only the address: `bookmark:<id>`, or `bookmark:<id>/<path>` for a file in a folder |

- **No Info.plist key, entitlement or permission** is needed: the user gives access by choosing the file.
- **The bookmark data stays in Swift**: it is in no channel answer, library row, Golpo backup, device backup, log or error text. Error texts are fixed sentences without a name or path. The random id is in Golpo's backup, as Android's document address is; on another device it leads nowhere and the book says "File missing".
- **Not a database table**, as the design first had it: the store plays the part of the grant list that Android keeps itself, so releasing unused entries (delete, replace, the start-up sweep) works unchanged and there is no schema version for it.
- **Renamed or moved files are found again**, because a bookmark follows its file; a bookmark that went stale is written anew. A deleted file, also one in "Recently Deleted", is missing; "Find the file" links the file or folder the user chooses, keeps position, bookmarks and chapters, and releases the old bookmark.
- **Access while a book is loaded** is held for all of its files (once for a folder), also paused, in the background and across a change of file, because AVPlayer opens the next file only when it gets there. It ends once: when the next book is loaded, when loading fails, when the player stops (also before a book is deleted) and when the app ends.
- **Deleting a linked book** releases its bookmark and never touches the file; there is no option to delete the file too. Nothing on the Swift side can write to or delete a file of the user.
- **A file path** goes from Swift to the player only. It is never stored, shown or logged, and the system's error text for a linked file (which holds its name) is dropped.
- **A file that is only in iCloud** (`notDownloaded`) is not linked and not downloaded behind the user's back: the summary says to download it in the Files app. A linked file whose download was removed later keeps its link and says "Not downloaded" instead of "File missing"; it is not played (that would make iOS download it) until the user has downloaded it in the Files app.

Checked by `make test-ios-rules` (the Swift rules on the Mac), `app/test/platform/ios_bookmarks_test.dart` `app/test/platform/audio/linked_files_player_test.dart` and the simulator journeys `ios-link` and `ios-linked-playback` ([device-tests.md](device-tests.md)). Only an iPhone shows the picker itself, files of other apps and iCloud Drive, and access after a restart of the phone.

## Plugin sign-in (PLG-408)

`host.auth.openSignIn` (design D7). Code: `app/lib/features/plugins/sign_in/`; packages and their review: `docs/third-party-native.md`.

| Platform | Where | Entry | Why |
|---|---|---|---|
| Android | manifest | `INTERNET` | The sign-in web view (and plugin traffic) in release builds |
| Android | manifest | `<activity com.linusu.flutter_web_auth_2.CallbackActivity>` exported, `VIEW`/`BROWSABLE`, `<data scheme="${golpoCallbackScheme}" host="callback">` | A Custom Tab returns the callback to the app. Only the flavour's own scheme: `golpo-plugin` when the build passes `GOLPO_FLAVOUR=store`, else `golpo-open-plugin` (`build.gradle.kts` reads the Flutter tool's `dart-defines`), so two installed flavours never receive each other's callbacks. Chrome's Auth Tab, used when available, returns the callback without the intent filter |
| Android | `src/debug/` only | `network_security_config.xml`: cleartext to `127.0.0.1` | The sign-in integration test's loopback login page; release and profile builds allow no cleartext |
| Android | `MainActivity.kt` / `SignInStore.kt` | channel `me.nafiulis.golpo/sign_in_store` | Wipes the WebView cookies, web storage and cache; reads named cookies (`HttpOnly` included) |
| iOS | `AppDelegate.swift` | same channel | Wipes every data type of `WKWebsiteDataStore.default()`; reads cookies with attributes |
| iOS | `Info.plist` | no `CFBundleURLTypes` (deliberately) | `ASWebAuthenticationSession` and the in-app web view intercept the callback scheme themselves; registering it would let any web page or app open Golpo with a forged callback |

Known platform limits: another Android app can declare the same custom scheme and, if the user picks it, receive a Custom Tab redirect (plugins must use OAuth `state` and PKCE; the host API document says so). On iOS the app cannot close an `ASWebAuthenticationSession` sheet itself, so a sign-in that times out or is cancelled by the host ends its call at once but the system sheet stays until the user closes it (its result is discarded). `webview_flutter` offers no non-persistent data store, so the sheet wipes the app's default web store before and after every sign-in instead; if the app is killed while a sheet is open, that sheet's cookies stay on disk until the next sheet wipes them first.

## Privacy declarations for "Find the place by listening" (LOC-701)

What the feature does, as the code does it today (`app/ios/Runner/Listening/`, `app/android/app/src/main/kotlin/me/nafiulis/golpo/listening/`; the rules are in `openspec/changes/locate-by-listening`, design D10):

- **What is processed.** When the listener has said yes to Golpo's question or turned the switch on, Golpo cuts about 15 seconds of the audiobook's own file, the seconds before the current position, and gives them to the speech recognition of iOS or, from Android 13, of Android. The system turns them into words. Golpo searches the companion text for those words.
- **Where.** On the device. The code uses only the recognition the system runs on the device (`SpeechTranscriber` and `DictationTranscriber` on iOS 26 and later; `SFSpeechRecognizer` with `requiresOnDeviceRecognition` on iOS 16.1 to 18, and only when `supportsOnDeviceRecognition` is true; on Android only `SpeechRecognizer.createOnDeviceSpeechRecognizer`, and only when `isOnDeviceRecognitionAvailable` is true). Where the system could do it only through a server, nothing is recognised.
- **What leaves the device.** Nothing. The audio window is held in memory and deleted after use; it is never written to a file. The recognised words are never stored, logged, shown or exported. Settings, Finding your place, "Last attempts", keeps the newest 20 attempts in memory until the app closes or the switch is turned off: time, result, reason, error names and numbers, the format and rounded size of the audio, how long each step took, and how many words were heard. It holds no word, title, file name or path, and leaves the app only when the listener chooses "Copy". There is no network call in the listening code. The system itself may download language data (from Apple, or from the maker of the Android recogniser) once, after the listener has agreed to a question that says so; that data is shared between apps and contains no audio of the listener.
- **The microphone.** Golpo never uses it. The audio comes from the book's file. The iPhone app has no `NSMicrophoneUsageDescription` and no audio session code in the listening code.
- **The microphone permission on Android** (owner's yes of 2026-12-28, design D6). Android demands `RECORD_AUDIO` for its speech recognition also when it hears a file. Golpo asks for it in one place in the code, after the listener has said yes (to Golpo's question under the text of a book, or with the switch) and has read why. Google documents that a recogniser that does not support a file as its source opens the microphone instead, and there is no way to ask beforehand. So Golpo stops the recognition at once when Android reports that a recording started while it runs, and after 3 seconds when the recogniser has not begun to read the file's audio (the owner's choice of 2026-12-28; loading its language model alone can take half a second). It switches the feature off on that device when the recording was the recogniser's, when words came although nothing was read, or when nothing was read three times in a row. On a device that opens the microphone without reporting it, the microphone could be open for up to 3 seconds. Golpo receives none of that sound and stores nothing. The text of the switch says all this.

### The permission text and when it is shown

| iOS | What the system shows | When |
|---|---|---|
| 26 and later | No permission dialog. Golpo asks its own question once, when the text of a book is first shown, and another before the system loads language data that is missing | Never at start-up |
| 16.1 to 18 | One system dialog, "Golpo would like to access Speech Recognition", with the text of `NSSpeechRecognitionUsageDescription` | After the listener says yes to Golpo's question or turns the switch on (`prepare`), once; never at start-up |

| Android | What the system shows | When |
|---|---|---|
| 13 and later | One system dialog, whether Golpo may record audio. Before it Golpo explains why Android asks | After the listener says yes to Golpo's question or turns the switch on, and then answers the explanation with "Continue"; after a refusal never again |
| 12 and older | Nothing: there is no switch | |

The text on the iPhone: "Golpo turns a few seconds of your audiobook into words on this device to find your place in the text. It does not use the microphone."

### Suggested answers for the stores (to be confirmed by the owner)

These are suggestions from the design, not declarations. The answers in the stores are the owner's own statements, and nobody has made them yet. The owner confirms or changes each one before the first upload.

| Where | Suggested answer, to be confirmed by the owner | Why |
|---|---|---|
| iPhone privacy manifest (`PrivacyInfo.xcprivacy`) | No change. `NSPrivacyCollectedDataTypes` stays empty, `NSPrivacyTracking` stays false | Speech recognition is not among the required reason API categories that Apple's page lists (read on 2026-12-27). A check keeps the manifest as it was (see below) |
| App Store Connect, App Privacy | Do not declare "Audio Data" | Apple: data that is processed only on the device is not "collected" |
| App Store Connect, review notes | Say where the switch is (Settings, Finding your place, "Find the place by listening"), that Golpo asks once when the text of a book is first shown and does nothing before a yes, and that the audio stays on the device | A reviewer who finds an unexplained speech permission text may ask |
| Google Play Console, Data safety | Do not declare audio as collected or shared | Google says that data processed only locally on the device and not sent off it is not collected. The permission list of the store page shows the microphone, because of `RECORD_AUDIO` |
| Google Play Console, notes for the review, and the store description | "Golpo asks for the microphone permission only if you say yes to Find the place by listening. Android requires it for its on-device speech recognition, which hears only the sound of your audiobook. Golpo records and stores nothing." | A listener or reviewer who sees the permission needs the reason |

Apple's page on required reason APIs and the Play Console help were read by the designer on 2026-12-27. The owner should read them again at the time of the upload, because both stores change their forms.

### What checks this

`app/test/platform/listening_privacy_test.dart` (a plain `flutter test`, so part of `make check`) holds the iPhone and Android rules; each rule is also run on a planted copy and must fail there:

- the iPhone app's `Info.plist` has `NSSpeechRecognitionUsageDescription` with a text;
- no plist of the iPhone app has `NSMicrophoneUsageDescription`;
- `PrivacyInfo.xcprivacy` is the one from before the feature, entry by entry; a new category, reason or collected data type fails it, and whoever needs one changes the test in the same commit and tells the owner, because the store answers above change with it;
- only the `main` `AndroidManifest.xml` names `RECORD_AUDIO`, once; no other source set (`debug`, `profile`, `e2e` and any flavour or build type that gets one) does, and no manifest has a foreground service of the type microphone;
- only `listening/ListeningChannel.kt` asks for it, and only `listening_controller.dart` lets it.

Beside it, `app/test/platform/ios/listening_sources_test.dart` checks the Swift code (no microphone, no audio session, no file, no log, no network, the old way only on the device and asking only in `prepare`), and `ListeningSourcesTest.kt` the Kotlin code (only the recogniser on the device, no recorder, no file, no log, no network).

## Privacy declarations for the audio outputs (add-playback)

What each output means for privacy, as the code does it today (`app/lib/features/audio_output/`, `app/lib/platform/audio/`, `app/android/app/src/main/kotlin/me/nafiulis/golpo/` and `packages/golpo_core/lib/playback/output/`; the rules are in `openspec/changes/add-playback`, specs `audio-output` and `playback-background`).

| Output | Permission or local network use | Leaves the phone |
|---|---|---|
| Phone speaker, wired headphones | None. | Nothing. |
| Bluetooth and AirPods on Android | Android asks for `BLUETOOTH_CONNECT` and `BLUETOOTH_SCAN` (`neverForLocation`), only when "Play on" first opens and after Golpo explains why. Without them the system output switcher still works. Bluetooth is never used to find a location. | Nothing. Device names stay on the phone. |
| Bluetooth and AirPods on iPhone | None from Golpo. The "AirPlay and Bluetooth" button opens the system route picker, which is the system's own screen. Golpo adds no Bluetooth usage text. | Nothing from Golpo. |
| AirPlay on iPhone | None from Golpo. The system route picker sends the audio to the speaker, as the system does for any app. No local network question for it, no Bonjour service in Golpo's plist. | Nothing from Golpo. |
| Cast, Android only | No new permission is declared in the app's manifest for it. The phone serves the one file being played over its own Wi-Fi address, to the speaker chosen, under a random address for that session. The address ends when the session ends. | The book file goes from the phone to the speaker on the local network only. No Golpo server is used. The speaker loads Google's Default Media Receiver page from the internet. |

What this means in short:

- No audio goes to a server of Golpo, for any output.
- The phone is the only server, and it runs only while a Cast session serves a file, on the local Wi-Fi.
- Device names and the list of outputs are not sent anywhere.

Suggested answers for the stores (to be confirmed by the owner; these are suggestions, not declarations):

| Where | Suggested answer | Why |
|---|---|---|
| App Store Connect, App Privacy | No change. Do not declare any data for AirPlay, Bluetooth or the route picker. | Nothing from these leaves the phone. |
| Google Play Console, Data safety | No change for the outputs. Do not declare device names or the output list as collected. | Nothing from them leaves the phone. |
| Store review notes (both stores) | If asked: "Golpo plays audio on the outputs the phone already offers. The Android Bluetooth permission is asked only when the listener opens the output list. Cast sends the book file from the phone to the listener's own speaker on the local network. Golpo has no server for audio." | A reviewer who sees Bluetooth or local network use needs the reason. |

`ACCESS_NETWORK_STATE`, which `LocalNetworkChannel.kt` needs to notice that the Wi-Fi changed and `QuietWorkChannel.kt` to ask whether the network is metered, is not in the app's own `AndroidManifest.xml`: a library adds it, and it is in the merged manifest of every variant (looked at on 2026-12-29). Android asks nobody for it. Before the Data safety form is filled in, check whether the Android version of that day asks for a local network permission for Cast.

## Deliberately absent

`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE` (use the system file picker), any location permission, `SYSTEM_ALERT_WINDOW`. No Bluetooth iOS usage string and no `NSBonjourServices`: there is no Cast on iOS (owner decision of 2026-12-26), so iOS never asks for local network access for an audio output; the one local network text is for the listener's own AI server. `app/test/platform/ios/no_cast_on_ios_test.dart` checks both. `ACCESS_LOCAL_NETWORK` of Android is absent too while Golpo targets an API below 37; the build adds it with the target (see the table above). Cast will need it then as well, and does not ask for it yet.

## Open items for later tasks

- `INTERNET` is declared in the main manifest since PLG-408 (sign-in). Still open for the task that first streams or caches audio: cleartext handling for just_audio's localhost proxy in release builds (`network_security_config`; the debug-only one allows `127.0.0.1` for tests) and the iOS `NSAppTransportSecurity` setting.
- Android 12+ may refuse to start a foreground service from the background. With `androidStopForegroundOnPause` the service leaves the foreground on pause; resuming from the notification, the lock screen or a headset is allowed because it comes through the media session. Resuming after the process was killed is task 2.8.
