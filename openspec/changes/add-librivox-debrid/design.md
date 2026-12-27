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

- Both TorBox and Premiumize are built. The owner accepts three things: a TorBox download link carries the TorBox API key in its address, the key goes to TorBox's own download hosts, and it sits in saved download entries while a download runs. It must never reach a log, a backup, a fixture, an error message, the activity log or a diagnostics export. It goes to no host other than TorBox's API host and TorBox's download hosts. (Since 2026-12-27 a download host is the server that a TorBox link names, whatever its domain: see D8 and D11.)
- Plugin settings gain a `secret` type in plugin API 1.1 (D1).
- No SHA-1 check. Downloads stay verified by size only, on every route.
- When a debrid download fails, or takes longer than 30 minutes, the app offers "Try again" and "Plugin settings". There is no silent fallback and no one-tap direct download.
- Settled by the lead on this design's recommendations: waiting stops after 30 minutes, and the provider's copy stays in the listener's account.

## Goals / Non-Goals

**Goals:**
- A listener with a TorBox or Premiumize key can download a LibriVox recording through that provider, with the same files, chapters and size checks as the direct route.
- Keys are stored in the keychain, never shown again, and never logged, backed up, recorded in a fixture or put in a message.
- The Premiumize key goes only to `www.premiumize.me`. The TorBox key goes only to `api.torbox.app` and to the server that a TorBox link names.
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

On the host side, `AcquisitionEnqueuer` gets a new outcome, `DownloadPreparing`. When the first `getDownload` fails with `rate-limited` and a `retryAfterSeconds`, the book screen shows "Preparing download" with Cancel. The step calls again after that many seconds, clamped to 10 to 120, until 30 minutes have passed since the first call (`downloadPrepareCap` in `DownloadLimits`). After that it shows "This is taking longer than usual" with "Try again" and "Plugin settings". Nothing is kept across a restart: the plugin's stored id lets a fresh tap continue. The plugin's progress text is not shown, because user-facing text stays host text. A refresh that meets `rate-limited` is `transient`, as today. (Superseded in part by D15, owner request of 2026-12-25: a preparing download becomes a persisted Downloads entry that survives leaving the screen and a restart, and shows the provider's name and progress from a validated structured detail. The plugin's message text is still never shown.)

Measured: the Beacon item (559 MB through web seeds) took 11 minutes on Premiumize and 22 on TorBox. Larger items will pass 30 minutes. The provider keeps fetching, so a later "Try again" finds the item ready.

### D5. Failure handling and the fallback rule

Plugin mapping:

| Provider answer | Code |
| --- | --- |
| Bad or missing key | `auth-required` |
| No plan, quota or fair use used up, slot limit full | `not-entitled`, with the reason in plain words |
| A download link that is not safe (D8) | `network`, "<provider> returned a link that is not usable" |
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

- `*.neur`, `*.ceur`, `*.nord` and `*.seur.tb-cdn.st`: the other European regions of TorBox's public server list, read once on 2026-12-24.
- `*` (NET-102): any public website, plugin API 1.3 (change `allow-any-host`).

**Any server for a handed-out link (owner decision of 2026-12-27, "Only for the download links").** Until 0.2.7 a link on a host outside this list was refused, and each new TorBox region or domain needed a plugin update. Both providers hand out links on servers that cannot be listed, so the limit of 2026-12-24 to five European regions is replaced. The named entries stay: the user sees them on the consent screens, and they are the plugin's own short list.

`*` lets the app accept any site, so the plugin limits itself. One function, `usableHost(url, use)` in `src/hosts.ts`, decides. `use` is `own-request` or `handed-out-link`:

- Both uses need `https`, port 443, no user part, no character that URL parsers read differently, and a public name: at least two labels, no IP address in any spelling, no local or reserved last label.
- `own-request` also needs a named entry. `fetchListed`, the only caller of `host.fetch` in the plugin, applies it to every request, and to the final address of the answer. The direct route applies it to its archive.org file URLs.
- `handed-out-link` is used once, in `checkLink` of `src/debrid/route.ts`, on the links in the answer of the provider's API to the request made in the same `getDownload` call. The plugin never fetches such a link itself.

Tests hold the plugin to this: a table for both uses, a comparison with the app's own matcher, and a scan of the sources for any other `host.fetch` or `handed-out-link`.

A link that fails is refused with `network` and "<provider> returned a link that is not usable". One `warn` line says so without the address, because a user part or a host name could hold the key. The plugin checks first because a descriptor the host refuses counts as a plugin fault toward suspension.

The plugin cannot narrow a direct archive.org file for the app: a redirect of such a file is held to the manifest, and so to any public website since `*`. These files carry no key and no header, and their sizes are checked. The one-label wildcard rule is not loosened.

### D9. Where a TorBox link exists, and when it is deleted

| Place | Form | Deleted when |
| --- | --- | --- |
| The plugin's return value and the bridge | in memory, during one `getDownload` call | the call ends |
| The gateway's validated descriptor | in memory | it is handed to the manager or refused |
| `DownloadManager._descriptors` (Dart) | in memory only. The `downloads` and `download_files` tables hold no URL: `download_files` keeps sizes, hashes, MIME type, validators and offsets, and `metadataJson` is documented as "never a URL, header or key" | hand-off (`_descriptors.remove` at finish), cancel and remove, app exit. Plugin removal cancels the plugin's downloads (add-plugin-runtime 6.21), which goes through cancel. An entry in needs-attention keeps it in memory until one of these; this is not at rest. A restart asks `getDownload` again. |
| Android `TransferSpecStore` | at rest, the requests of the active entry's running file and of the files behind it (add-search-and-downloads task 3.46: Android goes on without the app), one encrypted file each, AES-256-GCM with a non-exportable Keystore key, in `noBackupFilesDir`. WorkManager's input data holds only the entry id | each when its transfer ends; all of the entry's when one of its files fails (after a network failure without the app they stay, for at most 50 further runs, until one succeeds or the limit ends the entry), before a link refresh, when the entry is paused, held, cancelled or needs attention, when its plugin is removed, and at the next launch |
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

**With `*` in the manifest (NET-102).** The narrowed list then also holds the link's own registrable domain and one wildcard for each level down to the link's host, and never `*` (allow-any-host D6). So a TorBox link on `node-3.cdn-of-the-day.net` works, and the key in it goes to that server and no other: a redirect to another domain, archive.org and TorBox's other domains included, is refused before a request, even when the server copies the key into the `Location`. `secret_url_allowlist_test.dart` proves it with the manifest LibriVox ships. A Premiumize link carries no key (the plugin refuses one that does), so its redirects may go to any public website.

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

### D15. Preparing downloads shown in Downloads, with the provider and its progress (owner request of 2026-12-25)

The owner: when a download goes through Premiumize or TorBox and is not ready at once, nothing shows that it was sent there. Show the provider's progress; where there is none, add it to Downloads saying it was added to Premiumize or TorBox. Before this decision the wait lived in `AcquisitionEnqueuer` memory only (D4), showed only "Preparing download" on the plugin book screen, and vanished when the screen closed or the app restarted.

**What each provider tells us** (from the plugin's clients `src/debrid/torbox.ts`, `src/debrid/premiumize.ts` and the scrubbed fixtures in `fixtures/debrid/`; no live call was made for this design):

| Provider state | TorBox `GET /torrents/myitem` | Premiumize `GET /transfer/list` (the transfer's entry) | `stage` | `progress` |
| --- | --- | --- | --- | --- |
| Accepted, nothing moving | `download_state` `queued`, `metaDL`, `checkingResumeData`, or `stalled (no seeds)` with `progress` 0 (probe: 2 minutes of "stalled") | `status: queued` (documented; no fixture) | `queued` | absent |
| Stopped part way, nobody shares the rest (task 7.9) | `stalled…` with `progress` above 0 and `download_finished` false (recorded 2026-12-27: `stalled (no seeds)`, `progress` 0.936085, `availability` 0.936, no seeds or peers) | no such state: the transfer stays `running` with the same `progress` | `queued` | `progress` (TorBox) |
| Fetching at the provider | `download_state: downloading`, `progress` 0..1 (fixture 0.4), `eta` seconds (fixture 600; also `download_speed` in the public API, not in a fixture) | `status: running`, `progress` 0..1 (fixture 0.4), `message` like "from 0 peer" | `fetching` | `progress` |
| Fetched, copying to the provider's storage | `download_finished: true`, `download_present: false`, `download_state` `uploading…` (fixture "uploading (no peers)", `progress` 1) | `status: running`, `message` "File n of m uploaded" (fixture `progress` 0.9) | `finalising` | absent (TorBox says 1 and Premiumize's value during the copy is not a fraction of the copy) |
| Ready (descriptor returned, no detail) | `download_present: true` (`completed`, `cached`, also `uploading` once present) | `finished` or `seeding` with a `folder_id` | — | — |
| Failed | `failed`, `error`, `expired`, `missing…` | `error`, `timeout`, `deleted`, `banned` | — (`network`, D4) | — |

Changed by task 7.6 (2026-12-26, after a tablet run that showed 0%, 99%, 28%, 57%), and overriding the table where they differ: a figure is passed on only while the provider is fetching the files. For Premiumize that is a `running` transfer whose message names peers ("from 0 peer" is the recorded form); for TorBox it is `download_state` `downloading`. Every other state, `queued` included, sends its stage without a figure. In the app, a figure lower than the last one is not shown for that poll and becomes the new starting point; a figure is never held at its highest value. The early 99% was the genuine end of the fetch, not a message of another step (corrected 2026-12-26 from the tablet's own recording of one transfer: Premiumize reported `running` 0 to 99.8% with "N KB/s from 0 peer, 69 MB of 69.1 MB, 7 mins left", then, after a stretch the recorder missed (about 43 seconds, so the message of that step is NOT known; the app had no figure then, so it did not match "from N peers"), `finished`; earlier runs showed a second step with its own numbers (0%, 99%, 28%, 57%, finished) and the recorded fixture "File 2 of 3 uploaded"). Task 7.7 (plugin 0.2.6) first remembered the end of the fetch at a 99% figure; the tablet's next run (2026-12-26, 71 MB item: checks about 30 s apart saw 31%, 89%, then an answer without a figure for the last minute) showed that a check may never see 99%. Task 7.8: once ANY fetch figure above 0 has been seen for a transfer, or a message names files being copied or uploaded (TorBox `uploading`, `download_finished`), every later answer without a fetch figure carries the stage `finalising` ("Sent to {provider}. Almost ready."), except the provider's own `queued`; a figure, even 0, is shown as it is; never a figure above 0 means "Waiting for it to prepare the files" stays (honest). The memory is `reached` in the plugin's own storage record of the transfer (`debrid.<provider>.<item>`, beside the transfer id), holding the time of the last sign: it survives a restart and ends with the record; an older `reached: true` reads as a sign seen. It is not in the app because the app's entry holds the last answer and the schema may not change. "Almost ready" lasts 30 minutes from the last sign (the app's `downloadPrepareCap`, the design's limit for one preparation); each new sign restarts the 30 minutes. After that the plugin gives the transfer up like a stalled one (log line, record forgotten, `network` "could not fetch this recording"), so a dead transfer is not hidden; a transfer that showed a sign is not called stalled by the 10 minute rule.

Changed by task 7.9 (2026-12-27, tablet, TorBox, a 41 MB item it did not hold: 5% to 93% in 6.5 minutes, then "Waiting in its queue" for good): a fetch that stopped part way is not a place in a queue. How the plugin says it: **the stage `queued` together with a figure above 0**, which now means "the provider has a part and nobody shares the rest at the moment". No other answer of a first-party plugin has that form since task 7.6, the types do not change, and an older host shows "Preparing: 93%", which keeps the last figure. Rejected: a fourth stage word. It needs host API 1.4, an older host refuses the whole plugin ("needs a newer Golpo"), and it would say nothing more to the listener. The cost of the choice: the meaning is in the contract's text (`host.d.ts`, the source guide) and not in a type, so a plugin that sends a figure with `queued` for another wait gets a wrong sentence. A stopped fetch counts as a sign (`reached`), so the plugin does not give it up: it can continue. The existing limits stay: checks every 30 seconds, and at 30 minutes "This is taking longer than usual" with "Try again", "Plugin settings" and "Remove". That text is right for a stopped fetch; the plugin's own `network` failure ("The connection was lost") would not be. A stopped fetch keeps its figure in the app even when it is lower than the one before.

**The way out (task 7.9).** When the percent on the row has been the same for 5 minutes (`DownloadLimits.downloadPrepareStandstill`), at any stage, and a provider is named, the row and the book screen add one sentence and "Plugin settings" beside Cancel. Any stage, because a Premiumize transfer without sources stays `running`: its public API documents only `queued`, `running`, `finished`, `seeding` and `error`, a free-form `message` and no peer count, and "from 0 peer" is also what the recorded healthy transfers said at full speed. The app changes no setting and starts no other route (owner's decision). When the listener changes "Download from", the next poll reads it and the same entry gets the files. The moment of the last change is `figureSince` in the entry's `metadata_json`, beside the kept detail and written by the host: no schema change, and a restart does not start the 5 minutes again.

Neither provider gives a reliable byte count of its own copy step. Premiumize's `message` and TorBox's `eta` and speed are NOT passed on: the message is provider text, and an ETA that jumps would mislead. `queued` for TorBox and Premiumize and TorBox's speed field are taken from the providers' public API shapes, not from a recorded answer; task 7.3 adds a fixture per mapped state.

**Contract: host API 1.2, a `preparing` detail on a still-preparing answer.** `host.PluginError('rate-limited', message, { retryAfterSeconds, preparing })` where

```ts
interface PreparingDetail {            // every member optional; unknown members are dropped
  readonly provider?: string;          // where the files are being prepared: must equal a declared enum option label
  readonly progress?: number;          // 0..1, the provider's own fraction
  readonly stage?: 'queued' | 'fetching' | 'finalising';
}
```

- Since-1.2 member of `PluginErrorRetryOptions` (`ApiMinorsUpTo['1.2']`); `hostSupportedApi` becomes 1.2. A 1.0 or 1.1 plugin gets a compile error naming API 1.2, and at run time the host drops the member from a plugin that declares less than 1.2. A host that supports only 1.1 refuses a 1.2 plugin with the existing "needs a newer Golpo" message, so older hosts never see the field. Older plugins keep working: no detail means the fallback sentence.
- Honoured only on `getDownload` answers of code `rate-limited` that carry a `retryAfterSeconds` (the preparing path of D4). Ignored on every other code and entry point. `getTextDownload` has no preparing wait today, so the field is dropped there too; a later change can add it with the same rules.
- `provider`: the host trims it and then keeps it only if ALL hold: at most 40 characters (`maxPreparingProviderChars` in `packages/plugin_sdk/policy/limits.json`, generated into the Dart policy like the other limits); one line, no C0 or C1 control character, no bidi embedding, override or isolate (U+202A..U+202E, U+2066..U+2069), no zero-width or BOM character; unchanged by the plugin's `SecretRedactor` (DBR-602; a value the redactor would alter is dropped, never shown as `[redacted]`); and equal, character for character, to the `label` of an option of one of the plugin's own declared `enum` settings in its installed, signed manifest. Otherwise it is dropped. **Recommended label source: the manifest.** The plugin still names the provider (only it knows which route this transfer took), but it can only pick a string the listener already saw on the consent screen and in Plugin settings. For LibriVox those are exactly "TorBox" and "Premiumize" (and "LibriVox (archive.org)"), so the owner's words appear and a plugin cannot invent text such as a phone number or "Golpo support". Alternative (open choice for the owner): accept any sanitised short label. Rejected as the default because it puts free plugin text on a host screen.
- `progress`: kept only when it is a finite number with 0 ≤ p ≤ 1. NaN, infinities, negatives, values above 1 and non-numbers mean "unknown" (dropped, not clamped). Shown as `min(floor(p × 100), 99)` percent: never "100%" while still preparing.
- `stage`: kept only when it is one of the three words; anything else is dropped.
- A dropped member is not an error, not a fault and not a suspension strike: the detail is advisory. Nothing in it is rendered as rich text, a link or Markdown; it only fills a slot of a fixed host sentence. It never reaches a notification (below).

**Host and app: the preparing entry.**

- The first `rate-limited`-with-retry answer of a Download creates an entry in the download queue in a new entry state `preparing`, with the title, author, plugin and item id, a book id (kept when files arrive, as today) and no files. Later answers update it at each poll. The book screen and the Downloads tab both read this entry, so leaving the book screen changes nothing.
- **Persistence: no schema change; the schema stays at version 8.** `downloads.state` is a text column (`textEnum<DownloadEntryState>`) with no CHECK constraint on its values, so the new `DownloadEntryState.preparing` value needs no migration (task 7.4 confirms in the generated table code that no constraint lists the values; if one does, it stops and the lead decides on schema 9). Existing columns carry everything: `enqueued_at` is the moment of the first preparing answer and anchors the 30-minute cap (reset by "Try again"); `metadata_json` holds the last kept detail as `{"preparing":{"provider":…,"progress":…,"stage":…}}` (already validated, no URL, header or key, as the column's rule says) and is replaced by the hand-off metadata when files arrive; `state_reason` and `attention_fix` carry the outcomes below. A new state (not `waiting` with a reason) is chosen on purpose: the scheduler, the reconciler, storage checks, the hand-off and the queue notification act on `queued`, `waiting`, `active` and `paused`, and none of them may touch an entry with no files; a new value makes every exhaustive `switch` in the code show where it must be handled. The store gains two calls: create a preparing entry, and attach the descriptor's files to it (state `queued`, files `pending`, at the end of the queue) in one transaction.
- **No flicker, no duplicate:** the accepted descriptor is attached to the same entry (same id, same book id). The manager's merge of a repeat enqueue (`findOpenByTitle`) finds the preparing entry, so a second Download tap while preparing opens the same entry and starts no second poll.
- **After a restart:** at start-up the enqueuer reads the `preparing` entries and resumes each one's poll with one `getDownload` call at once, then at the plugin's `retryAfterSeconds` clamped to 10..120 s as before. No second transfer is created at the provider: the plugin keeps the provider's transfer id in `host.storage` (`debrid.<provider>.<identifier>`, D4 step 2) and only reads the status; even if that record is gone, D4 step 3 looks up the info hash in the account before adding. If the cap has passed while the app was closed, the one call is still made (the item may be ready); if it still answers preparing, the entry shows the taking-longer outcome.
- **Background:** polling runs only while the app's Dart side runs (in the foreground, and on Android while the process stays alive in the background). No background job is scheduled. When the process is gone, preparation continues at the provider, and the app catches up when it is opened again. The spec says this plainly.
- **Offline:** no `getDownload` call is made while the device is offline; the entry shows the offline sentence; the first poll happens as soon as the device is online. The cap keeps counting (wall clock).
- **Wi-Fi only:** polls are small API calls and are made on any network; the setting governs the file transfer, so once files arrive the entry waits for Wi-Fi as today.
- **Outcomes kept from D4 and D5:** Cancel (book screen or Downloads row) removes the entry, makes no further call, and leaves the provider's copy in the listener's account. The 30-minute cap turns the entry into `needsAttention` with reason `prepare-too-long` and fix `retry-plugin-settings` (existing `PluginSettingsAttentionFix.retryAndSettings` code): "This is taking longer than usual" with "Try again" (back to `preparing`, cap restarted) and "Plugin settings", plus "Remove". Any other failure while preparing turns it into `needsAttention` with the existing plugin-settings fixes of D5 (with "Try again" meaning "ask `getDownload` again", not a file refresh). A failure of the FIRST call still creates no entry and shows on the book screen as today.
- **Plugin removal** removes its preparing entries with its other downloads.
- **Notifications:** a preparing entry is neither counted nor mentioned in the queue-summary or finished/needs-attention notifications (`buildQueueSummary` counts `active`, `queued`, `waiting` and `paused` only, which already excludes it). No plugin-supplied text, not even the manifest label, enters a notification. The needs-attention notification of a `prepare-too-long` entry, if any, uses its existing fixed wording.
- Accessibility: the entry's status line is announced politely once when the entry appears ("Preparing download", as today), not at each poll; the percent is in the row's semantics label; Cancel is a 44 pt target; 200% text wraps.

**Screen wording (fixed host strings; `{provider}` is the kept `provider`, `{plugin}` the manifest name, `{n}` the percent, `{m}` whole minutes):**

| Where | Condition | Text |
| --- | --- | --- |
| Status line (row and book screen) | preparing | "Preparing download" (unchanged) |
| Detail line | provider and progress | "Sent to {provider}. Preparing: {n}%" |
| Detail line | stage `queued`, progress above 0 | "Sent to {provider}. Stopped at {n}%: nobody is sharing the rest of the files right now." (no provider kept: "{plugin} is preparing this download. Stopped at …") |
| Detail line | provider, stage `queued`, no progress | "Sent to {provider}. Waiting in its queue." |
| Detail line | provider, stage `fetching`, no progress | "Sent to {provider}. Waiting for it to prepare the files." |
| Detail line | provider, stage `finalising` | "Sent to {provider}. Almost ready." |
| Detail line | provider, nothing else | "Sent to {provider}. Waiting for it to prepare the files." |
| Detail line | no provider kept | "{plugin} is preparing this download." (with ": {n}%" appended as "{plugin} is preparing this download: {n}%" when progress is known) |
| Time line | under a minute / later | "Waiting less than a minute" / "Waiting {m} min" |
| Detail line | offline | "Offline. Golpo will check again when you are back online." |
| Extra line, with the button "Plugin settings" | provider and progress, the same percent for 5 minutes, online | "Nothing has changed for a while. You can keep waiting, cancel, or change where {plugin} downloads from in its settings." |
| Progress bar | progress known / unknown | determinate at {n}% / indeterminate |
| Button | preparing | "Cancel" (and "Plugin settings" with the extra line) |
| Needs attention | cap | "This is taking longer than usual" with "Try again", "Plugin settings", "Remove" |

**`not-found` from a plugin without an account (folded in from REF-733).** LibriVox 0.2.3 throws `not-entitled` reason `not-found` for a recording that is not finished or not in the catalogue. `PluginSettingsFailure.of` ignores the reason, so the listener sees "LibriVox could not prepare this download. Its activity log says why." with "Plugin settings", which no setting can fix. Smallest rule, no contract change (`not-found` is already a reason a plugin may set): for a plugin WITHOUT the `account` capability, a first-request `getDownload` failure `not-entitled` with reason `not-found` is shown as the fixed host text "This title is not available from {plugin} right now." with no "Plugin settings" and no "Try again"; the Download action stays offered. No plugin text is shown (the plugin's message already reaches the activity log through 6.2), so no new sanitising is needed. At a refresh the reason keeps today's `not-entitled` needs-attention row (a recording that vanishes mid-download is not this case). Plugins with an account keep their texts.

**Threat note for the new plugin-supplied fields.** A hostile or buggy plugin controls `provider`, `progress` and `stage`. Risks: spoofed host text (phishing words, fake "Golpo" messages), layout or reading-order attacks (bidi overrides, control characters, very long text), secret leakage (a key placed in the label), log or notification injection, and a misleading 100%. Mitigations: the provider must equal a label from the plugin's own signed manifest that the listener saw at consent, after length, line, control, bidi and zero-width checks and an unchanged-by-redaction check; progress outside 0..1 is unknown and the display stops at 99%; stage is a closed set; all three only fill fixed sentences, are never a link, rich text or notification text, and are never logged by the host beyond the existing once-per-download preparing entry (which logs the message, redacted, not the detail). The detail is at rest only in `metadata_json` of the device-local queue, which no backup includes. Residual: a plugin can show any of its own option labels as "Sent to …" for a transfer that went elsewhere; the plugin chooses the route anyway, so this adds no power.

## Risks / Trade-offs

- [The TorBox key is in TorBox download URLs and at rest in the Android request store while a file runs] -> accepted by the owner. The store is Keystore-encrypted in `noBackupFilesDir` and deleted at the end of each transfer. The URLs are never logged (D10), and redirects stay in the link's own domain (D11).
- [A provider's API hands out a link on a hostile server] -> the TorBox key in that link goes there. Accepted by the owner on 2026-12-27: the answer comes from TorBox's API over HTTPS, which already holds the key. File sizes are still checked.
- [LibriVox shows "Can contact any website"] -> true for the app's rule and said on every screen; the plugin's own limit is in its code and tests (D8), which the app does not enforce.
- [Size-only verification] -> same-length different bytes from a provider are not detected (D3). Accepted.
- [The provider fetches the whole item, about 6 times the bytes] -> stated in the settings help text; neither API selects files.
- [Long preparation] -> the preparing state, the stored id, and "Try again" after 30 minutes.
- [Provider terms] -> both APIs are public and meant for third-party clients, and the torrents are archive.org's own public-domain items.

## Migration Plan

Additive. The plugin-package delta MODIFIES "Settings schema" of add-plugin-runtime, so this change is archived after add-plugin-runtime. Order: contract and host (group 1), host download behaviour (group 2), settings UI (group 3), plugin (group 4), docs (group 5). LibriVox moves to API 1.1 only in group 4, and to API 1.3 with NET-102. An installed 0.2.7 waits for the user's approval of the new access and keeps its settings and keys (allow-any-host D11). Rollback: reverting the plugin leaves the direct route. Secret values are removed with the plugin or by the update that drops the settings.

## Open Questions

None open. The owner's decisions of 2026-12-23 and the lead's settlement of the cap and the provider's copy answer every earlier question.

D15 (2026-12-25) takes these defaults, which the owner may change: the provider label must be a declared enum option label of the plugin's manifest (alternative: any sanitised label of at most 40 characters); a preparing entry is not counted or named in any notification; polls run on cellular even with "Wi-Fi only"; the persistence uses a new `preparing` entry state with no schema change (schema stays 8).
