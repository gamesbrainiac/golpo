# iOS background transfer engine (SRD-317)

Task 3.17 of `add-search-and-downloads` (design D8, D12, D13). The iOS twin of the Android engine (SRD-316). **Off by default on iOS**: only a build with `--dart-define=GOLPO_NATIVE_TRANSFER=1` (or `=true`) uses it; every other iOS build keeps the Dart `HttpRangeEngine` in the foreground. The flag and the one rule are shared with Android (`useNativeTransferEngine`, `nativeTransferEngineBuilderProvider`), where the engine is on by default since task 3.45 and `=0` turns it off. It has not run on an iPhone yet: the device checklist at the end is the owner's check.

## Where it lives

| Part | File |
| --- | --- |
| Dart engine (channel side) | `app/lib/platform/downloads/ios_transfer_engine.dart` |
| Shared Dart channel engine (Android and iOS) | `app/lib/platform/downloads/native_transfer_engine.dart` |
| Channel | `app/ios/Runner/Downloads/DownloadsChannel.swift` |
| Session, tasks, deferred finalisation | `app/ios/Runner/Downloads/BackgroundTransferEngine.swift` |
| Host, allowlist, address, URL and header rules | `app/ios/Runner/Downloads/TransferRules.swift` |
| Request validation, part-file containment | `app/ios/Runner/Downloads/TransferSpec.swift` |
| Journal (transfers finished or failed while the app was not running) | `app/ios/Runner/Downloads/TransferJournal.swift` |
| Pre-resolution | `app/ios/Runner/Downloads/PreResolution.swift` |
| After-the-fact hop audit (connection metrics) | `app/ios/Runner/Downloads/HopAudit.swift` |
| Response and error rules | `app/ios/Runner/Downloads/ResponseRules.swift` |
| Log | `app/ios/Runner/Downloads/TransferLog.swift` |
| Debug-only self-test | `app/ios/Runner/Downloads/TransferSelfTest.swift` |
| Tests | `app/test/platform/downloads/ios_engine_test.dart` (fake channel), `app/ios/RunnerTests/TransferRules/` (Swift rules on the Mac: `make test-ios-rules`, also run by the Dart test on macOS) |

## How a file moves

1. Dart checks what it can (URL rules, the part file is `DownloadPaths.partFile` of the request, header names, sizes, offset) and calls `start`.
2. Swift validates everything again (`TransferSpec.parse`): the part file must be the engine's own path for the entry and ordinal in the **current** container, compared as canonical paths (`realpath`, so `/var/...` and `/private/var/...` are one directory). No absolute path is ever stored; every path is derived again from the entry id and ordinal when it is used, so a container that moved after an app update is no problem.
3. Swift measures the part file (its length is the truth; a part without a validator to resume against is truncated and `restarted` is sent), checks the URL, **pre-resolves** the host and refuses the hop when any address is not public, then makes one background download task with `Range: bytes=<length>-` and `If-Range`, or continues a paused task from its resume data (kept in memory only).
4. The system moves the bytes, also while the app is suspended or not running, and relaunches the app in the background to deliver the result (`sessionSendsLaunchEvents`; `AppDelegate` keeps the completion handler and calls it after `urlSessionDidFinishEvents`).
5. **Deferred finalisation.** Inside `didFinishDownloadingTo` the body is moved (a rename, same volume) to `Application Support/GolpoTransfer/segments/<entry>-<n>.seg`: the system deletes its temporary file when that callback returns. When the task completes the response is judged (status, `Content-Range`, validators, size, every hop of the connection metrics) and the segment is appended to the part file (or replaces it for a full answer). An append interrupted half way leaves a correct prefix. Hash, decryption and hand-off stay Dart's, run when the app runs; a short background task keeps the app awake for about 25 s after a file finishes so Dart can start them.
6. The result goes to Dart as an event when Dart listens and started the transfer; otherwise it stays in the journal and `recovered()` reports it at the next launch. The reconciler adopts a finished file once and acknowledges it; a death in between re-reports it and the file is already adopted.

The journal is `Application Support/GolpoTransfer/journal.json`: file protection `completeUntilFirstUserAuthentication` (class C, so a relaunch after a reboot while the phone is locked but was unlocked once can still read and write it; class A would lose finished files then), excluded from backup, and it holds ids, states, byte counts, validators, host names, allowlist patterns and header **names** only: never a URL, a path, a header value or resume data.

## Channel contract

Same names as Android: `me.nafiulis.golpo/downloads` (`start`, `pause`, `cancel`, `recovered`, `acknowledge`) and `me.nafiulis.golpo/downloads/events`; same start map, same events, same failure kinds. One addition: `recovered()` may report `{id, state: failed, kind, detail}` for a transfer that failed while nobody listened. The Dart side logs it (`GolpoTransfer: <id>: failed while the app was not running: <kind> (<detail>)`) and acknowledges it; the reconciler resumes the file from its part file, as on Android, where such work is simply not listed. Android behaviour is unchanged (the shared Dart engine only does this for iOS).

## Security rules

| Rule | Enforced | Tested |
| --- | --- | --- |
| HTTPS only, default port, no userinfo, no IP literal | Dart before `start`; Swift `UrlRules.check` for hop 0, every redirect the delegate sees and every request in the metrics | `ios_engine_test.dart` (policy cases, every URL vector through the engine), `make test-ios-rules` (URL vectors) |
| Allowlist on every hop: case, trailing dot, IDN/punycode, one-label wildcard, no suffix tricks | Same places (`HostRules`, `Allowlist`: line-by-line port of the Dart and Kotlin code) | host and URL vectors in Swift and Dart |
| At most 5 redirects | Redirect delegate; hop audit counts 3xx answers in the metrics | `make test-ios-rules` (hop audit) |
| Descriptor headers only to the descriptor's own host | Redirect delegate builds the next request anew (URLSession copies every header otherwise); hop audit fails the body when a request to another host carried one | hop audit checks |
| No private, loopback, link-local, CGNAT, multicast, unspecified, broadcast, documentation, reserved, IPv4-mapped, NAT64, 6to4 or Teredo address | Pre-resolution of hop 0 and of every redirect the delegate sees; hop audit on the connected address of every request | address vectors, `localhost` through `getaddrinfo`, rebinding cases in the hop audit |
| Size limit | Cancelled while bytes arrive (`didWriteData`), checked again on the finished body; the part file is deleted on overrun | response rules checks |
| No cache, no cookies, no credentials | Session configuration (`urlCache`, `httpCookieStorage`, `httpShouldSetCookies`, `urlCredentialStorage` all off); challenges other than server trust are rejected | self-test `session` stage |
| Default TLS trust only, TLS 1.2 minimum, no ATS exception | `performDefaultHandling` for server trust; `Info.plist` has no `NSAppTransportSecurity` | `ios_engine_test.dart` (Info.plist) |
| Part files only at the engine's own path | `StagingDirectory` (canonical paths, symlinked entry directory refused) | `make test-ios-rules` (two spellings, traversal, symlink), Dart part-file cases |
| Specific failure reasons, never a generic "interrupted" | Every refusal and error has fixed text naming the check or the error domain and code | Dart detail cases, Swift error classification checks |

## Pre-resolution and the residual risk

A background `URLSession` resolves names inside the system's transfer daemon, so the engine cannot pin the connection to an address it vetted, as the Dart and Android engines do. Instead it resolves each host itself (`getaddrinfo`) before the task is made and before following every redirect it is asked about, and refuses the hop when any address is not public.

**What remains (accepted in the design's Risks):** the daemon resolves the name again on its own. A hostile DNS server can give the engine a public address and the daemon a private one (DNS rebinding); the request then reaches the private address. The engine sees this afterwards in the task's connection metrics (the remote address of every request) and throws the body away (`unsafeLink`), but the request itself was made. Also, Apple states that background sessions follow redirects themselves when the app is not running, without asking the delegate: those hops are only checked afterwards from the metrics, a hop to a host the engine did not vet must show a public connected address, and a request that carried descriptor headers to another host fails the transfer. When the system reports no metrics at all, a body is accepted only from the first host or a redirect host the engine vetted; a redirect chain the system followed unseen that ends back on the first host cannot be detected then. The descriptor headers are part of the request the system's daemon keeps until the task ends: that store is the operating system's, not Golpo's database, but it is not Golpo's secure storage either.

## Info.plist and project

- `Info.plist`: **no change for the engine.** A background `URLSession` needs no background mode (`UIBackgroundModes` stays `audio`), no ATS exception and no entitlement or capability; nothing needs a provisioning profile.
- `Runner.xcodeproj`: a `Downloads` group under `Runner` with the ten Swift files, each in the Runner target's Sources phase (checked by `ios_engine_test.dart`).
- `AppDelegate.swift`: reconnects to the session at every launch and forwards `handleEventsForBackgroundURLSession`; registers the channel.
- `Info.plist` has `NSSupportsLiveActivities` for the download Live Activity (task 3.28), which is separate from this engine: the extension is `app/ios/GolpoDownloadsActivity`, the app side is `DownloadActivityController.swift`. No entitlement, no push.
- No Swift package, no CocoaPods, no new Dart dependency (Foundation, CryptoKit, UIKit and the C library only).

## Log

Subsystem `me.nafiulis.golpo`, category `GolpoTransfer`. Simulator: `xcrun simctl spawn booted log stream --level info --predicate 'category == "GolpoTransfer"'`. Device: Console.app on the Mac, iPhone selected, search `category:GolpoTransfer`, Action > Include Info Messages. Lines name the transfer id, host names, HTTP statuses and error codes; never a full path (at most the last two components), a query, a header or a token. The Dart side prints `GolpoTransfer:` lines in debug builds (`flutter run` console).

## Self-test (debug builds only)

Inert unless asked for. Simulator, after `cd app && fvm flutter run -d <simulator> --dart-define=GOLPO_NATIVE_TRANSFER=1` once (or any install of a debug build):

```
xcrun simctl launch --terminate-running-process booted me.nafiulis.golpo \
  -GolpoTransferSelfTest 'https://archive.org/download/<item>/<file>.mp3' \
  -GolpoTransferSelfTestAllow 'archive.org,*.archive.org,*.us.archive.org'
xcrun simctl spawn booted log stream --level info --predicate 'category == "GolpoTransfer"'
```

iPhone (debug build installed from Xcode or `flutter run`): `xcrun devicectl device process launch --device <udid> --terminate-existing me.nafiulis.golpo -- -GolpoTransferSelfTest '<url>' -GolpoTransferSelfTestAllow '<patterns>'`, or put the two arguments in Xcode's scheme (Run > Arguments Passed On Launch), and read Console.app. A trigger file `Library/Application Support/golpo-transfer-selftest` with `url=` and `allow=` lines works too (read once, renamed to `.done`); without a `url=` line only the first four stages run. Every stage logs `SELFTEST <stage>: PASS|FAIL ...`: `paths` (path_provider's spelling and the `/private` spelling of the part file are accepted, a traversal is not), `journal` (round trip, class C on a device, excluded from backup), `session` (the background configuration), `rules` (fixed vectors), `dns`, `redirect <n>` (only if the system asks the delegate), `metrics` (every request and the class of its connected address) and `get` (a background download of the first KiB).

## Device checklist (owner, iPhone, debug build with the flag)

1. Install with `cd app && fvm flutter run -d <iPhone> --dart-define=GOLPO_NATIVE_TRANSFER=1`; open Console.app filtered on `category:GolpoTransfer` and see `engine: session ready`.
2. Run the self-test with the LibriVox "Beacon Second Reader" file URL and the LibriVox plugin's allowlist: all stages PASS, `paths` says "both spellings", `journal` says protection `NSFileProtectionCompleteUntilFirstUserAuthentication`. Note whether `redirect <n>` lines appear (the system asked the delegate) and whether `metrics` lists a connected address class for every request.
3. Download the Beacon Second Reader from the LibriVox plugin with the app in front: progress moves, the log shows `task made`, `body ... kept`, `hops from metrics: ...`, `body appended|in place`, `completed`; the book reaches the library and plays.
4. Start another download, lock the phone at about 20 %, wait for it to finish (watch Console.app): `relaunched by the system` or `background events delivered`, then `completed`; unlock: the book finishes ("Finishing" briefly) and plays.
5. Start a download, swipe the app away (force quit) at about 30 %, reopen: the log shows `the user force-quit the app` and `recovered: ... failed`, the entry resumes without user action and completes; it does not start twice.
6. Start a download, then kill the app from Xcode (Stop) while it runs and keep the phone on Wi-Fi: the transfer continues (`recovered: <id> running` at the next launch, then `acknowledged` and a new start that says `continuing from resume data`).
7. Pause at about 50 %, wait a minute, resume: the log says `resume data kept in memory` then `continuing from resume data`, and the transfer does not start from zero.
8. Turn on Wi-Fi only (default), switch Wi-Fi off with cellular on during a download: the entry waits (`waiting for an allowed network` or the app's "Waiting for Wi-Fi"); tap "Download now on cellular": it proceeds on cellular.
9. Reboot the phone with a download running, do not unlock for a few minutes, then unlock and open the app: the entry resumes or is adopted, nothing is lost, no `journal: unreadable` line.
10. Update the app (install a newer debug build over it) with a paused download: after the update the download resumes from its part file (the container path changed; no `part file is outside the downloads directory` refusal).
11. Cancel a running download: the part file is gone (Storage summary), no later event for it.
12. In Console.app, search the whole run for `Bearer`, `token=`, `/var/mobile` and `Application Support`: no query string, header value or full path appears in a `GolpoTransfer` line.
