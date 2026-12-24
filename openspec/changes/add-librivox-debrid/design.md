# Design

## Context

The bundled LibriVox plugin (`plugins/org.golpo.librivox/`, `src/download.ts`) builds a descriptor from two requests: the LibriVox feed record (sections, archive identifier) and `https://archive.org/metadata/<identifier>` (file names, formats, sizes). It returns `https://archive.org/download/<identifier>/<file>` URLs. Those URLs redirect once to a `dn*.ca.archive.org` or `ia*.us.archive.org` server. It picks each section's `listen_url` file, which for LibriVox is the 64 kbps MP3, else the 64 kbps MP3 with the section number. It sends no `sha256`, because the archive publishes only MD5 and SHA-1. So the host checks the size of each file and nothing else.

The owner wants an optional route through TorBox or Premiumize, with the listener's own API key typed into the plugin's settings. The plugin contract today has no secret setting (`docs/plugins/reference/manifest.md`: "There is no secret type: credentials use sign-in"; `docs/plugins/guides/security.md`: "Do not use a setting for a token"). Setting values sit in the `plugin_settings` table, are returned by `host.settings.all()`, and are not registered for redaction. `backup_exporter.dart` already keeps keys whose names contain `apikey`, `api_key`, `token` and similar out of backups, but only by name.

Hard rules that stay: plugins return descriptors and never touch files. The download engines (Dart `http_range_engine.dart`, Android `AndroidWorkEngine`, iOS `IosBackgroundEngine`) allow only HTTPS on port 443, check the allowlist on every redirect hop, allow public addresses only and at most 5 redirects, and send descriptor headers only to their own host. Network wildcards match exactly one label. `getDownload` has a 120 second deadline, 2 seconds of CPU and no timers. `host.fetch` has a 20 second deadline per request and a 10 MiB response limit. A plugin never throws `plugin-fault` and may set only the reasons `cancelled` and `not-found` (owner decision of 2026-12-15).

### What the live probe found (2026-12-23, owner's accounts, item `beacon_second_reader_2006_librivox`)

The archive item has 362 files (559,389,780 bytes). Its torrent has 360 files (559,297,850 bytes). It holds every one of the 68 `_64kb.mp3` files the direct route downloads (93,094,749 bytes), with sizes identical to the metadata. It also holds the 128 kbps and VBR MP3s, an M4B, page scans, OCR text and images. The torrent's BitTorrent v1 info hash is `86ead4939ad1263b19a0445500ba234a091a7f46`. Its tracker is `bt1.archive.org` and its web seeds are archive.org download URLs. At the time of the probe it had no seeding peers. Neither provider had it cached.

| | TorBox | Premiumize |
| --- | --- | --- |
| API host | `api.torbox.app`, paths under `/v1/api` | `www.premiumize.me`, paths under `/api` |
| Key | `Authorization: Bearer <key>` on every call except `torrents/requestdl`, which takes it only as the query parameter `token` (documented) | `Authorization: Bearer <key>` on every call (documented as recommended; `apikey=` is legacy) |
| Account check | `GET /user/me`: plan, `is_subscribed` | `GET /account/info`: `premium_until`, `limit_used` (fair-use fraction 0 to 1) |
| Cached? | `GET /torrents/checkcached?hash=<btih>&format=list&list_files=true`: an empty list when not cached | `POST /cache/check` with `items[]=magnet:?xt=urn:btih:<btih>`: `response: [false]` when not cached |
| Add | `POST /torrents/createtorrent`, multipart field `file` (the `.torrent`) or `magnet`; `seed=3` (do not seed), `allow_zip=false`; answers `torrent_id` and `hash` | `POST /transfer/create`, multipart field `file` (the `.torrent`) or `src` (a magnet or URL); answers `id`, `type: torrent` |
| Status | `GET /torrents/myitem?id=<id>&bypass_cache=true`: `download_state`, `progress` 0..1, `download_finished`, `download_present`, `eta`, `files[]` once present | `GET /transfer/list`: the transfer's `status` (`queued`, `running`, `finished`, `seeding`, `error`), `progress`, `message`, `folder_id` when finished |
| Ready after | about 22 minutes: "stalled (no seeds)" for 2 minutes, "downloading" from web seeds (0.15 to 0.97 MB/s), "uploading" with `download_finished: true`, then "completed" with `download_present: true` and `cached: true`. Ready means `download_present: true`. `expires_at` was set to 24 hours after completion. | 11 minutes 20 seconds: "running" from web seeds (about 1.3 MB/s), then "File n of 360 uploaded" (a copy to cloud storage), then "finished" with a `folder_id` |
| Files | `files[]` once present: `id` (an integer per file), `short_name`, `name` (`<item>/<file>`), `size`, `mimetype`, `md5` (empty here). 360 files, the 68 chosen ones with the archive's sizes | `GET /folder/list?id=<folder_id>`: 360 `file` entries with `name`, `size`, `mime_type`, `crc32`, `link`. The 68 chosen ones have the archive's sizes |
| Download link | `GET /torrents/requestdl?token=<key>&torrent_id=<id>&file_id=<id>&redirect=false` answers the CDN link in `data`; with only the header it is refused (422 `VALIDATION_ERROR`). `requestdl/batch` takes `file_ids` as integers | `link` in the folder list, ready to use |
| Link host | `nexus-294.weur.tb-cdn.st` (three requests, same host): two labels below `tb-cdn.st`, so one wildcard per CDN region (`*.weur.tb-cdn.st`). The documented `user_ip` parameter picks the nearest region, so other regions exist | `0-cdn2-ovh-fra.energycdn.com` to `3-cdn2-ovh-fra.energycdn.com`: one label below `energycdn.com` |
| Link use | **the CDN link carries the API key itself as its `token` query parameter** (checked by comparison, not printed). Without `token` the CDN answers 400 "missing field `token`". The link was not fetched with the key, because the probe rules allow the key only to `api.torbox.app` | no redirect, no header needed, `206` for `Range: bytes=0-1023`, `Content-Range` with the full size, `Last-Modified`, no `ETag`, `Content-Type: application/octet-stream`; no key in the link; the first 1024 bytes are identical to archive.org's |
| Link lifetime | documented: the link must be started within 3 hours (the same page also says 1 hour) | not documented; the path carries the time the link was made |
| Rate limits | 300 requests per minute per key; adding uncached torrents 60 per hour; 429 `RATE_LIMIT_EXCEEDED` with `Retry-After` | no numbers published; codes `rate_limit_reached` and `account_limit_reached` |
| Bad key | HTTP 401, `error: BAD_TOKEN` (wrong key) or `NO_AUTH` (none) | HTTP 200, `status: error`, `code: authentication_failed` |
| Errors | `{ success, error, detail, data }`; also 422 `VALIDATION_ERROR` and 404 `ITEM_NOT_FOUND` | `{ status: "error", message, code }`, HTTP 200 for business errors; `transient_error` |
| Clean-up | `POST /torrents/controltorrent` `{ torrent_id, operation: "delete" }`: deleted, then 404 `ITEM_NOT_FOUND` | `POST /folder/delete` removed the files and the transfer |

Neither provider lets the caller choose files of a torrent at add time, so the provider fetches the whole item (here about 6 times the bytes the listener downloads). Both providers use the archive's web seeds, so for an uncached item the provider is no faster than archive.org. The route pays off when the item is cached or the listener cannot reach archive.org well.


## Owner decisions (2026-12-23, recorded in `openspec/config.yaml`)

- Both TorBox and Premiumize are built. The owner accepts three things: a TorBox download link carries the TorBox API key in its address, the key goes to TorBox's own download hosts, and it sits in saved download entries while a download runs. It must never reach a log, a backup, a fixture, an error message, the activity log or a diagnostics export. It goes to no host other than TorBox's API host and TorBox's download hosts.
- Plugin settings gain a `secret` type in plugin API 1.1 (D1).
- No SHA-1 check. Downloads stay verified by size only, on every route.
- When a debrid download fails, or takes longer than 30 minutes, the app offers "Try again" and "Plugin settings". There is no silent fallback and no one-tap direct download.
- Settled by the lead on this design's recommendations: waiting stops after 30 minutes, and the provider's copy stays in the listener's account.

## Goals / Non-Goals

**Goals:**
- A listener with a TorBox or Premiumize key can download a LibriVox recording through that provider, with the same files, chapters and size checks as the direct route.
- Keys are stored in the keychain, never shown again, and never logged, backed up, recorded in a fixture or put in a message.
- The Premiumize key goes only to `www.premiumize.me`. The TorBox key goes only to `api.torbox.app` and TorBox's download hosts.
- An item the provider must fetch first works without the listener tapping again and again, within the existing entry point limits.
- The contract grows by one additive piece (host API 1.1: the secret setting).

**Non-Goals:**
- Other providers, OAuth sign-in, streaming, zip links, other bitrates, silent fallback, checksums beyond size, and cleaning up the provider's copy.
- Any loosening of the download engines' transport rules or of the one-label wildcard rule.

## Decisions

### D1. A `secret` setting type in host API 1.1, read through `host.settings.secret`

Packages: `packages/plugin_sdk/schema/manifest.schema.json`, `packages/plugin_sdk/types/host.d.ts`, `packages/plugin_sdk/policy/limits.json`, the manifest vectors, `packages/golpo_core/lib/src/plugins/plugin_manifest.dart` and `api_compatibility.dart`, `packages/golpo_plugin_host/lib/src/services/plugin_settings_service.dart`, and a new `secret_settings_store.dart` beside it.

- Manifest: `type: "secret"`. The default must be `""`, and the type is allowed only with `apiVersion` 1.1 or later. `options` is ignored, as for other non-enum types. `password` stays refused.
- Storage: the host's own keychain store (the `FlutterSecureKeyValueStore` that content keys use), under the key `golpo.plugin.<pluginId>.setting.<key>`. This is not the plugin's `host.secureStorage` namespace: the plugin needs no `permissions.secureStorage`, and its 32-entry quota is untouched. A value is at most 1024 characters (`secretSettingMaxChars` in `limits.json`) and is trimmed.
- Reading: `host.settings.secret(key)` resolves to the string or `null`. Before the value crosses the bridge, the host `add`s it to the plugin's `SecretRegistry`, the same as for a `secureStorage` read. When a runtime loads, the host registers every secret setting the plugin has. `settings.get(secretKey)` resolves to `null`, and `settings.all()` leaves secret keys out.
- Exposure: `HostSettings.secret` is a since-1.1 member (`ApiMinorsUpTo['1.1']`). A plugin declaring 1.0 gets a compile error naming API 1.1, and at run time the member is absent. `hostSupportedApi` becomes `1.1`.
- Removal and update: the remove path (`install/remove.dart`) deletes `golpo.plugin.<id>.setting.*`. An update deletes the values of secret keys the new manifest no longer declares, or whose type changed.
- Backups and exports: the values never enter `plugin_settings`, so they never reach `sections/settings.json`. The settings screen and the log export show secret rows as "Set" or "Not set" only.

Alternatives considered: ordinary `string` settings (they break the project's rule, sit in the database and are not redacted by value); a plugin-written `secureStorage` key (the plugin has no UI to ask for it); OAuth through the `account` capability (it needs a client id per provider and the whole account flow for free titles); a per-secret `sendTo` host list enforced in fetch (a plugin can transform the value, so the allowlist stays the real boundary). All rejected.

### D2. The settings and the route

`downloadRoute` (enum `direct`, `torbox`, `premiumize`, default `direct`), `torboxApiKey` (secret) and `premiumizeApiKey` (secret). Both keys may be set; the route picks which one is used. When the chosen provider has no key, `getDownload` throws `auth-required` ("No TorBox API key is set") before any request. The plugin never falls back to the direct route on its own. The route is read on every `getDownload`, refreshes included.

### D3. A refresh after a route change, now that there is no checksum

The host accepts a refreshed descriptor only when it lists the same files in the same order with equal sizes (and equal `sha256`, which LibriVox never sends). SHA-1 would have added a content check. Without it, the following makes a route change safe:

1. Both routes choose the files by the same rule, from the same archive.org metadata, and take every `sizeBytes` from that metadata, never from the provider. So the count, order and sizes are identical on every route by construction.
2. On a provider route, the plugin matches the provider's files to the chosen files by exact file name. The torrent keeps the archive's names. Before returning a descriptor, the plugin checks that each provider size equals the archive size. A missing file or a different size refuses the descriptor (D6).
3. New host rule: when a refresh moves a file to a different registrable domain (for example `archive.org` to `energycdn.com`), the manager discards that file's partial bytes and validators and starts it from 0. A partial file is therefore never stitched from two different servers' copies. Files already complete are kept.
4. After the transfer, the host checks the length of every file, as today.

Residual risk, accepted with the owner's "size only": a provider that serves different bytes of exactly the same length is not detected. The bytes come over HTTPS from the provider the listener chose and pays for.

### D4. The provider flow inside `getDownload`, and "not ready yet"

`getDownload` has 120 seconds and no timers, so one call does one step and returns:

1. Read the feed record and the archive metadata (cached for 10 minutes by `Client`, as today), and choose the files.
2. Read the provider's id for the item from `host.storage` (`debrid.torbox.<identifier>` or `debrid.premiumize.<identifier>`: the id and the time it was added. This is not secret, because it is useless without the key.)
3. With no stored id: look for the info hash in the account (TorBox `mylist`, Premiumize `transfer/list`), then in the provider's cache (`checkcached`, `cache/check`). If it is in neither, fetch `<identifier>_archive.torrent` from archive.org (`bytes` response type) and upload it as a multipart `{ base64 }` body (TorBox with `seed=3` and `allow_zip=false`). Then store the id. A cached torrent is added the same way, and it is ready at once.
4. Read the status. If it is not ready, throw `rate-limited` with `retryAfterSeconds: 30` and a progress message. If it failed, or is stalled with no progress for 10 minutes since the stored add time, throw `network` and drop the stored id. If the id is unknown to the provider, drop it and repeat step 3 once.
5. When ready (TorBox `download_present: true`, not only `download_finished`; Premiumize `finished` with a `folder_id`): list the files, match and check them (D3), get the links (D7), and return the descriptor with `expiresAt` set to now plus 50 minutes.

Provider requests never go through `Client`'s 10-minute response cache. That cache keys entries by request URL in `host.storage`, and a TorBox `requestdl` URL carries the key. Its answer carries the key too. The request cap for a provider call is 8.

On the host side, `AcquisitionEnqueuer` gets a new outcome, `DownloadPreparing`. When the first `getDownload` fails with `rate-limited` and a `retryAfterSeconds`, the book screen shows "Preparing download" with Cancel. The step calls again after that many seconds, clamped to 10 to 120, until 30 minutes have passed since the first call (`downloadPrepareCap` in `DownloadLimits`). After that it shows "This is taking longer than usual" with "Try again" and "Plugin settings". Nothing is kept across a restart: the plugin's stored id lets a fresh tap continue. The plugin's progress text is not shown, because user-facing text stays host text. A refresh that meets `rate-limited` is `transient`, as today.

Measured: the Beacon item (559 MB through web seeds) took 11 minutes on Premiumize and 22 on TorBox. Larger items will pass 30 minutes. The provider keeps fetching, so a later "Try again" finds the item ready.

### D5. Failure handling and the fallback rule

Plugin mapping:

| Provider answer | Code |
| --- | --- |
| Bad or missing key | `auth-required` |
| No plan, quota or fair use used up, slot limit full | `not-entitled`, with the reason in plain words |
| An unlisted download host (D8) | `not-entitled` |
| 429 or `rate_limit_reached` | `rate-limited`, with `Retry-After` (30 when absent) |
| 5xx, an unreadable or wrong-shaped answer, a size mismatch, a failed provider transfer | `network` |
| The host's own `network` errors | rethrown unchanged |

Host side, for a plugin without the `account` capability:

| Failure | Shown | Actions |
| --- | --- | --- |
| `auth-required` | "Check this plugin's settings" | "Plugin settings" |
| `not-entitled` | "<plugin> could not prepare this download. Its activity log says why." | "Try again", "Plugin settings" |
| `network` | "<plugin> could not be reached. Try again." (task 6.2; the store text "You own this title. Download will retry." was wrong for a plugin with no account) | "Try again", "Plugin settings" |
| the 30-minute cap | the "taking longer" text | "Try again", "Plugin settings" |

The same fixes apply in the Downloads needs-attention table at a refresh.

"Its activity log says why" is made true by the host, not left to each plugin (task 6.2): when `getDownload` (first request or refresh) or `getTextDownload` ends in an error the plugin reported or a plugin fault, the gateway writes one host entry to that plugin's log with the entry point, the error code and reason and the plugin's own message. The message is redacted and bounded exactly as the plugin's `host.log` lines are. A preparing wait (`rate-limited`) is logged once per download, not once per poll. The listener changes the route in Plugin settings and taps Download again: two taps, never silent, no one-tap direct download.

The provider's copy stays in the listener's account. No entry point runs after the host finishes, and both providers expire old items on their own.

### D6. File choice

The provider route reuses the direct route's file choice exactly: the 64 kbps MP3 named by `listen_url`, else the one with the section number. Only the URL source differs. The archive's own `.torrent` is the only torrent used. A chosen file missing from the provider's list after it says ready is `not-entitled`, with the file named. A size mismatch is `network` ("TorBox's copy does not match archive.org").

### D7. Where each key goes, and when TorBox links are made

- Premiumize: the key goes only to `www.premiumize.me`, in `Authorization: Bearer`. Its CDN links carry no key and need no header.
- TorBox: the key goes to `api.torbox.app` in `Authorization: Bearer`, except `requestdl`, which TorBox accepts only with `token=<key>` in the query. The plugin calls `requestdl/batch` with `redirect=false`. It never returns the `redirect=true` permalink (an `api.torbox.app` URL). The CDN links it returns carry the key as `token`, and the CDN refuses them without it (probe). The owner accepted this. No descriptor file carries `headers` on either route.

Can `requestdl` be called late, just before each file starts? Not without a new contract piece, and the owner chose the simple option. All links are requested in the `getDownload` that returns the descriptor. The existing refresh path then renews them: the host calls `getDownload` again before a file starts or resumes when `expiresAt` is within 60 seconds, and after a 401, 403 or 410. With `expiresAt` 50 minutes ahead, links in the host are at most 50 minutes old when a file starts. A shorter expiry would hit the limit of 3 refreshes per entry per run on long downloads, so 50 minutes stays. The links live in memory, and at rest only in the one store named in D9.

### D8. Allowlist additions, host by host

Added to `permissions.network` in `manifest.json` and `src/index.ts`:

- `api.torbox.app`: every TorBox API call.
- `www.premiumize.me`: every Premiumize API call.
- `*.energycdn.com`: Premiumize file links. The probe saw `0-` to `3-cdn2-ovh-fra.energycdn.com`, each one label below `energycdn.com`. This form holds for every Premiumize server name seen.
- `*.weur.tb-cdn.st`: TorBox file links in the region seen (`nexus-294.weur.tb-cdn.st`, two labels below `tb-cdn.st`).

The other TorBox regions are not documented in the API reference, and the probe saw only `weur`. TorBox documents a keyless endpoint, `GET /v1/api/speedtest` ("Authorization: None needed"), that lists its CDN servers with region and server name. Task 4.3 reads it once, without a key, while writing the manifest. It adds one `*.<region>.tb-cdn.st` entry per region whose server names are `<server>.<region>.tb-cdn.st`, and records the date of the reading in the plugin README. Regions that appear later are unknown until a plugin update.

Unlisted host: before returning a descriptor, the plugin checks every link host against its own network list (the constant shared with `index.ts`). A miss throws `not-entitled` with the message "This TorBox download server is not on the plugin's list yet: <host>". It also writes a `warn` log entry with the host name only, so the list can be extended in a plugin update. The host shows the `not-entitled` text of D5, and the activity log names the host. The plugin checks first because a descriptor the host's allowlist refuses counts as a plugin fault toward suspension. A listener tapping Try again would then suspend LibriVox. The one-label wildcard rule is not loosened.

### D9. Where a TorBox link exists, and when it is deleted

| Place | Form | Deleted when |
| --- | --- | --- |
| The plugin's return value and the bridge | in memory, during one `getDownload` call | the call ends |
| The gateway's validated descriptor | in memory | it is handed to the manager or refused |
| `DownloadManager._descriptors` (Dart) | in memory only. The `downloads` and `download_files` tables hold no URL: `download_files` keeps sizes, hashes, MIME type, validators and offsets, and `metadataJson` is documented as "never a URL, header or key" | hand-off (`_descriptors.remove` at finish), cancel and remove, app exit. Plugin removal cancels the plugin's downloads (add-plugin-runtime 6.21), which goes through cancel. An entry in needs-attention keeps it in memory until one of these; this is not at rest. A restart asks `getDownload` again. |
| Android `TransferSpecStore` | at rest, the current file's request only, AES-256-GCM with a non-exportable Keystore key, in `noBackupFilesDir`. WorkManager's input data holds only the transfer id | the transfer ends (done or failed), is paused, cancelled or acknowledged |
| iOS `BackgroundTransferEngine` | in memory. `TransferJournal` stores no URL (its header says "Never a URL"). The system's background-transfer daemon holds the `URLRequest` of the running task | the task completes, fails or is cancelled. Golpo cannot wipe the daemon's copy earlier; cancel ends the task |
| Dart `HttpRangeEngine` (tests, foreground fallback) | in memory, the current request | the transfer ends |

Task 2.5 proves each deletion row where no test exists today: Dart memory after hand-off, cancel, failure-then-cancel and plugin removal; the Android store after done, failure, pause, cancel and plugin removal; iOS journal contents. Removing the key in Settings does not touch links already in these places. The secret sheet's Remove text says "Downloads in progress keep using this key until they finish or are cancelled."

### D10. Every place a URL could be logged or shown, and the proof

| Place | Today | Proof (task 2.6) |
| --- | --- | --- |
| Android `GolpoTransfer` (`TransferLog.kt`) | host names, ids, exception classes; `clean` strips paths, queries and `token=` | JVM unit test drives a transfer whose URL has `token=<sentinel>` through success, a 403, a redirect refusal and a failure; fails if the sentinel appears in any line |
| iOS `GolpoTransfer` (`TransferLog.swift`) | the same rules; journal never stores a URL | the host rules check (`make test-ios-rules`) with the same sentinel |
| Dart engine and `downloads_composition.dart` | `debugPrint` of message and exception type only | Dart test over the same flows, capturing `debugPrint` and the engine's errors |
| Plugin activity log and its export (`log_exporter.dart`) | host redaction by registered value and by `token=` pattern | test: the plugin logs the link and throws an error containing it; the stored entries and the export contain no sentinel |
| Downloads tab error details and needs-attention text | host codes and host text only (`errorCode`, `stateReason`) | widget test: a failing sentinel download shows no sentinel in any text or semantics label |
| Library backup export | download tables hold no URL; secret settings are not in `plugin_settings` | test: the backup after a sentinel download and a set key contains neither value |
| Crash or diagnostics export | none exists in the app today (the plugin log export is the only export) | none needed; the task states it and re-checks with a search for export code |

The sentinel is registered as a plugin secret, as `host.settings.secret` does for a real key, so an unexpected host log line is also scrubbed by value. The tests use an unregistered sentinel as well, to prove the engines' own `clean` rules, which do not see the registry.

### D11. Redirects of a TorBox link

The token is part of the original URL's query. On a redirect, every engine builds the next request from the server's `Location` only: the original query is not carried over (Dart `http_range_engine.dart`, Kotlin `RangeTransfer.kt` hops, and on iOS the system's redirected request is vetted in the redirect delegate). Every hop must pass the allowlist, HTTPS on port 443 and public addresses before it is sent. So the token reaches another host only if TorBox itself puts it in a `Location`. Even then, only a host on the allowlist can receive it.

The plugin's allowlist also holds archive.org and Premiumize's CDN, so a redirect from TorBox to those would pass today. New host rule: a descriptor file whose URL contains a value registered as a secret of the plugin is transferred with its allowlist narrowed to the patterns under the URL's own registrable domain (`*.weur.tb-cdn.st` and the other `tb-cdn.st` regions for a TorBox link). A redirect off TorBox's download hosts is then refused like any off-allowlist hop. The gateway marks such files at acceptance; it has the registry. The manager passes the narrowed list to whichever engine runs the file, so no engine changes. The probe saw no redirect on either provider's links.

### D12. What never reaches logs, backups or fixtures

- Keys: never in `plugin_settings`, a backup, a log entry, an error message, `host.storage`, `Client`'s cache, a fixture or a diagnostics export. The plugin never logs a request URL, a link or an answer body of a provider.
- Provider ids and account details (email, customer id, plan): never logged and never in a message.
- Fixtures: recorded once by the owner with the SDK's record mode, then scrubbed. Every key, in `Authorization: Bearer`, in `token=` (API URLs and CDN links) and in `apikey=`, becomes the fixed placeholder `TEST-KEY`. Links become `https://<real host>/fixture/<file>?token=TEST-KEY` on the real host name, and ids, emails and customer ids are replaced. `test/fixtures-scrubbed.test.ts` fails on any `token`, `apikey` or Bearer value other than `TEST-KEY`, on any run of 20 or more letters, digits and hyphens after `token=`, on an email address, and on fields named `customer_id`, `email` or `auth_id` with a value.

### D13. Tests

- SDK and host: manifest vectors for `secret`, `host.settings.secret`, redaction, absence from `all()`, and keychain removal on plugin removal and update.
- Core: the preparing loop on a fake clock, the non-account fix texts, the secret-URL allowlist narrowing, the restart from 0 on a domain change at refresh, link lifetimes (D9) and leak proofs (D10).
- App: secret rows, consent, the preparing state, "Try again" and "Plugin settings".
- Plugin: vitest on the SDK harness with the scrubbed fixtures for both providers. `make check` makes no live request.
- BDD: feature files for every scenario of the delta specs, tagged `@wip @<task>` until built.

### D14. Owner-run device checklist

1. LibriVox detail screen: three new rows, keys "Not set". Paste the TorBox key, Save: "Set". Reopen: the field is empty.
2. Route "TorBox", "Beacon Second Reader", Download: "Preparing download", then "Added to downloads" within 30 minutes. 68 files download, the book plays.
3. The same with "Premiumize" on a popular (likely cached) title.
4. Remove the TorBox key, keep route "TorBox", Download: "Check this plugin's settings" and "Plugin settings". Switch to "LibriVox (archive.org)", Download: the direct download starts.
5. Airplane mode while "Preparing download": an offline message, no crash. Back online, Download again: the provider's dashboard shows one item, not two.
6. `adb logcat -s GolpoTransfer` during a TorBox download, then export the plugin log and a library backup. Search all three for the first 8 characters of each key: no match.
7. Remove the LibriVox plugin, restore built-in plugins: both keys are "Not set".

## Risks / Trade-offs

- [The TorBox key is in TorBox download URLs and at rest in the Android request store while a file runs] -> accepted by the owner. The store is Keystore-encrypted in `noBackupFilesDir` and deleted at the end of each transfer. The URLs are never logged (D10), and redirects are narrowed to TorBox's hosts (D11).
- [An unknown TorBox region] -> refused before any fault, the host name in the activity log, and the region added in a plugin update.
- [Size-only verification] -> same-length different bytes from a provider are not detected (D3). Accepted.
- [The provider fetches the whole item, about 6 times the bytes] -> stated in the settings help text; neither API selects files.
- [Long preparation] -> the preparing state, the stored id, and "Try again" after 30 minutes.
- [Provider terms] -> both APIs are public and meant for third-party clients, and the torrents are archive.org's own public-domain items.

## Migration Plan

Additive. The plugin-package delta MODIFIES "Settings schema" of add-plugin-runtime, so this change is archived after add-plugin-runtime. Order: contract and host (group 1), host download behaviour (group 2), settings UI (group 3), plugin (group 4), docs (group 5). LibriVox moves to API 1.1 only in group 4. Rollback: reverting the plugin leaves the direct route. Secret values are removed with the plugin or by the update that drops the settings.

## Open Questions

None open. The owner's decisions of 2026-12-23 and the lead's settlement of the cap and the provider's copy answer every earlier question.
