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

## Goals / Non-Goals

**Goals:**
- A listener with a TorBox or Premiumize key can download a LibriVox recording through that provider, with the same files, chapters and checks as the direct route.
- API keys are stored in the keychain, never shown again, never logged, backed up or recorded, and sent only to their provider's API host.
- An item that the provider must fetch first works without the listener tapping again and again, within the existing entry point limits.
- The contract grows by the smallest additive piece that does the job (host API 1.1).

**Non-Goals:**
- Other providers, OAuth sign-in, streaming, zip links, other bitrates, silent fallback, cleaning up the provider's copy (see the proposal's out-of-scope list).
- Any change to the download engines' transport rules.

## Decisions

### D1. A `secret` setting type in host API 1.1, read through `host.settings.secret`

Packages: `packages/plugin_sdk/schema/manifest.schema.json`, `packages/plugin_sdk/types/host.d.ts`, `packages/plugin_sdk/policy/limits.json`, the manifest vectors, `packages/golpo_core/lib/src/plugins/plugin_manifest.dart` and `api_compatibility.dart`, `packages/golpo_plugin_host/lib/src/services/plugin_settings_service.dart`, a new `secret_settings_store.dart` beside it.

- Manifest: `type: "secret"`, default must be `""`, allowed only with `apiVersion` 1.1 or later. `options` is ignored as for other non-enum types. `password` stays refused.
- Storage: the host's own keychain store (the `FlutterSecureKeyValueStore` that content keys use), key `golpo.plugin.<pluginId>.setting.<key>`. It is not the plugin's `host.secureStorage` namespace. The plugin needs no `permissions.secureStorage` and its 32-entry quota is untouched. The value is at most 1024 characters (`secretSettingMaxChars` in `limits.json`), trimmed.
- Reading: `host.settings.secret(key)` resolves to the string or `null`. Before the value crosses the bridge, the host `add`s it to the plugin's `SecretRegistry`, the same as a `secureStorage` read. When a runtime loads, the host registers every secret setting the plugin has, so a value the plugin copied elsewhere is still redacted. `settings.get(secretKey)` resolves to `null` and `settings.all()` leaves secret keys out, so a plugin that dumps its settings to the log cannot leak them.
- Exposure: `HostMembersSince['1.1'] = { settings: { secret } }`. Strictly the member sits on `host.settings`, so the type change is to `HostSettings` with a since-1.1 method. A plugin declaring 1.0 gets a compile error that names API 1.1, and at run time the member is absent. `hostSupportedApi` becomes `1.1`.
- Removal and update: the remove path (`install/remove.dart`) deletes `golpo.plugin.<id>.setting.*`. An update deletes values of secret keys the new manifest no longer declares, or whose type changed.
- Backups: the values never enter `plugin_settings`, so they never reach `sections/settings.json`. A test proves it, in the same way the content-key tests do.
- Diagnostics: the settings screen's export and the plugin log export show secret rows as "Set" or "Not set" only.

Alternatives considered:
- Ordinary `string` settings with names containing `apikey`: they break the project's own rule and would sit in the database, be returned by `settings.all()` and not be redacted by value. Rejected.
- `permissions.secureStorage: true` and a plugin-written key: the plugin has no UI to ask for the key, so the host would still need a new UI path. That path would be more contract, not less. Rejected.
- OAuth with the `account` capability: both providers document OAuth, but it needs a registered client id per provider and the whole account flow (`signIn`, `getAccount`, `acquire`) for free titles. The owner asked for keys in settings. Rejected for now; listed as a later option.
- Restricting a secret to declared hosts (`sendTo`), with the host refusing a fetch that carries the value elsewhere: a plugin can transform the value, so this only protects against accidents. The allowlist is the real boundary. Not added; noted as an open question.

### D2. An optional `sha1` on download files (also 1.1)

Packages: `packages/plugin_sdk/types/entry-points.d.ts`, `packages/golpo_core/lib/src/plugins/contracts/download_descriptor.dart`, `packages/golpo_core/lib/src/downloads/file_verification.dart`, `download_store.dart` (the expected digest), `descriptor_refresher.dart`.

`sha1` is 40 lower-case hex digits. The verifier computes SHA-1 with `package:crypto` (already a `golpo_core` dependency) in the same pass and isolate as SHA-256. A mismatch is a `hashMismatch`. The refresh equality check compares `sha1` too. Where the expected digest is stored: the `download_files` table has an expected `sha256` column. Adding `sha1` needs a column, which is a schema change. To avoid one, the expected digests are stored as the existing text column's value in a tagged form (`sha256:<hex>` or `sha1:<hex>`, or both joined with a space). The reader treats an untagged value as SHA-256, so stored rows stay valid. If the lead prefers a real column, that task needs a schema version from the lead (task 1.8 says so).

SHA-1 is broken for collisions, not for second preimages. Here the expected value comes from archive.org's metadata over HTTPS, and the bytes come from a third party. An attacker would need a second preimage of a fixed file, which is not feasible. That makes SHA-1 adequate for this use.

The LibriVox plugin sends `sha1` on both routes (D6), so the direct route gains a checksum too.

### D3. The settings and the route

`downloadRoute` (enum `direct`, `torbox`, `premiumize`, default `direct`), `torboxApiKey` (secret), `premiumizeApiKey` (secret). There is one route, not "debrid on/off plus provider", so the screen never shows a meaningless combination. Both keys may be set at once, and the route picks which one is used.

The chosen provider has no key: `getDownload` throws `auth-required` "No TorBox API key is set" before any request. The host shows "Check this plugin's settings" with "Plugin settings" (D8). The plugin never falls back to the direct route on its own.

The route is read on every `getDownload`, including refreshes. Because both routes give the same files, sizes and digests (D6), a refresh after a route change passes the host's equality check and simply carries new URLs. A file in progress restarts from zero when the new server does not honour the old validator. That is the existing behaviour.

### D4. The provider flow inside `getDownload`, and "not ready yet"

`getDownload` has 120 seconds and no timers, so it cannot wait for a provider that needs minutes. Polling in a tight loop would burn the provider's rate limit and the request cap. One `getDownload` call therefore does one step and returns:

1. Read the feed record and the archive metadata (as today; both cached for 10 minutes by `Client`). Choose the files (D6).
2. Read the provider id for `<provider>.<identifier>` from `host.storage` (key `debrid.torbox.<identifier>` or `debrid.premiumize.<identifier>`; the value is the provider's id and the time it was added. It is not secret, because it is useless without the key).
3. No stored id: ask the provider whether the info hash is already in the account (TorBox `mylist` filtered by hash; Premiumize `transfer/list` by name or hash) or cached (`checkcached`, `cache/check`). If not, fetch the archive's `<identifier>_archive.torrent`. This is 92 KB here and needs the plugin's `bytes` response type and a hand-built multipart body; `host.fetch` sends `{ base64 }` bodies. Upload it with the add call, then store the id. A cached torrent is added the same way, because both providers make a cached add instantly ready.
4. Read the status. Not finished: throw `rate-limited` with `retryAfterSeconds: 30` and the message "Preparing at TorBox: 42%". Failed (`error` status, or TorBox `download_state` an error or stalled with no progress for 10 minutes since the stored add time): throw `network` "TorBox could not fetch this recording" and remove the stored id. An unknown id (404 or not in the list): remove it and go back to step 3 once in the same call.
5. Finished: list the files, match them to the chosen files by name (the torrent keeps the archive's file names; TorBox `short_name`, Premiumize `name`), check each size against the archive's, get the links (D5), and return the descriptor with `expiresAt` = now + 50 minutes. TorBox's own documentation gives 1 or 3 hours to start a link. Premiumize gives no number, so 50 minutes is the safe common value. A refresh costs one call per route: TorBox `requestdl/batch`, or Premiumize `folder/list`.

The number of requests per call stays within a bounded cap per route (the `Client` cap rises from 3 to 8 for the provider routes: feed, metadata, list or cache check, torrent, add, status, file list, links). TorBox `requestdl/batch` gives every link in one call. Premiumize's folder list already carries every link.

On the host side, `rate-limited` with `retryAfterSeconds` already means "call again after that". The download step today turns every failure into "Download will retry" with a manual "Download now". Task group 2 makes `AcquisitionEnqueuer` honour it for the first request: a new outcome `DownloadPreparing(retryAt, message?)`. The book screen shows "Preparing download" and Cancel. The step calls again after the given seconds, clamped to 10 to 120. It gives up after 30 minutes from the first call (`downloadPrepareCap` in `DownloadLimits`) and then offers "Try again". It keeps nothing across a restart; the plugin's stored id makes a fresh tap continue where it was. The plugin's progress text is not shown, because the rule "plain host text for the user, never plugin text" stays. Only the host's "Preparing download" is shown. This change affects every source plugin that throws `rate-limited` with a retry time on `getDownload`, which is the right generic meaning. The mock store does that only for a real 429, and then waiting is also correct.

A refresh that meets `rate-limited` (the provider evicted its copy and is fetching again) is `DescriptorFetchError.transient`, as today. The refresher's 3-refresh limit then puts the entry in needs-attention with Retry. That is acceptable for a rare case. No new refresh logic is added.

Ready means: TorBox `download_present: true` (not only `download_finished`, which comes first while TorBox still copies to storage); Premiumize status `finished` with a `folder_id`. Cap of 30 minutes: the Beacon item took 11 minutes on Premiumize and 22 minutes on TorBox, for 559 MB through web seeds at about 1 MB/s. Larger LibriVox items (several GB with all formats) will exceed 30 minutes. They end with "This is taking longer than usual" and "Try again", and the provider keeps fetching in the meantime, so a later tap finds the item ready.

Alternative considered: return a descriptor at once and let the download engine wait. The host requires sizes and HTTPS URLs before anything is queued, and the provider links do not exist yet. Rejected.

### D5. Network allowlist additions, host by host

Added to `permissions.network` in `manifest.json` and `src/index.ts`:

- `api.torbox.app`: the TorBox API (account, cache check, add, status, links). Every TorBox call goes here.
- `www.premiumize.me`: the Premiumize API. Every Premiumize call goes here.
- `*.energycdn.com`: Premiumize file links. The probe saw `0-` to `3-cdn2-ovh-fra.energycdn.com`, each one label below `energycdn.com`, with no redirect. A listener in another region gets another server name of the same form.
- `*.weur.tb-cdn.st` and one entry per other TorBox CDN region: TorBox file links. The probe saw `nexus-294.weur.tb-cdn.st`, two labels below `tb-cdn.st`. The other region labels are not documented. Task 4.3 lists the region labels from TorBox's CDN documentation or from the owner's own requests (D12 step 2). A link in an unlisted region is refused by the plugin with a clear message (below). Held with the TorBox route (Open Question 1).

The engines' rules are not loosened. If a provider ever hands out a link two labels deep, the plugin refuses it before returning the descriptor ("TorBox gave a link on a host this plugin does not allow", D7) rather than returning a descriptor the host would refuse. A new wildcard is then added in a plugin update after a check. The probe found no case that needs a multi-label wildcard.

The permission summary on the consent screen lists the new hosts. Because LibriVox is bundled and first-party, the update consent rules for bundled plugins apply as they do today.

### D6. File choice and integrity

The provider route reuses the direct route's choice exactly. That is the 64 kbps MP3 named by `listen_url`, else the one with the section number, from the archive metadata. Only the URL source differs. Sizes and `sha1` come from the archive metadata for both routes, never from the provider. The provider's size for each chosen file must equal the archive's, else `network` "TorBox's copy does not match archive.org". A chosen file missing from the provider's list after it says "finished" is `not-entitled` with the file named. The archive's own torrent is the only torrent used. The plugin fetches it from `archive.org/download/<identifier>/` and never accepts a magnet or a torrent from anywhere else. The host then verifies length and SHA-1 of every file after transfer, so a provider or CDN that serves other bytes is caught. A file without a valid `sha1` in the metadata gets no `sha1`, and the size check alone still applies. This can happen with old items, and it is what the direct route does today.

### D7. Failure handling, and the fallback rule

Mapping (plugin side): a bad or missing key is `auth-required`. No plan, quota or fair-use exhausted, or slot limit full is `not-entitled` with the reason in the message. 429 or `rate_limit_reached` is `rate-limited` with `Retry-After`, or 30 seconds. 5xx, an unreadable answer, a wrong shape or a size mismatch is `network`. A failed provider transfer is `network`. The host's own `network` errors (offline, timeout) are rethrown unchanged.

Fallback: the brief's default was "offer Download directly instead". The host cannot offer that in one tap without knowing the plugin's route setting, which would need another contract piece, for example a `getDownload` option or a manifest marker for "the download route setting". This design instead shows the host's text for the code with the action "Plugin settings" (D8). There the listener picks "LibriVox (archive.org)" and taps Download again: two taps, never silent. A one-tap "Download directly instead" is an owner question (Open Questions 3).

The provider's copy is left in the listener's account after the download. Deleting it would need the plugin to run after the host finishes, which no entry point does, and the listener may want it. TorBox and Premiumize expire old items on their own.

### D8. "Plugin settings" for `auth-required` from a plugin without an account

`AcquisitionController` and the needs-attention fix table map `auth-required` to "Sign in". For a plugin without the `account` capability there is no sign-in, so the host shows "Check this plugin's settings" with "Plugin settings", which opens `PluginDetailScreen` for the plugin. Packages: `packages/golpo_core/lib/acquisition/`, `packages/golpo_core/lib/src/downloads/download_state_machine.dart` (fix kinds), `app/lib/features/book_detail/`, `app/lib/features/downloads/`.

### D9. What never reaches logs, backups or fixtures

- Keys: never in `plugin_settings`, a backup, a log entry (redacted by value, D1), an error message, `host.storage`, a descriptor, the download tables or a fixture. The plugin never logs a request URL of `requestdl`, because the TorBox key is in its query. The host's `token=` pattern redaction is the second line of defence.
- Provider ids and account details (email, customer id, plan): never logged by the plugin and never in a message.
- Download links: in the descriptor and therefore in the download tables, as the mock store's signed URLs already are. Never logged by the plugin. The host's download logs already log host names only (task 4.8 checks this again for the native engines). Premiumize links carry no key. TorBox links carry the key (D10, Open Question 0).
- Fixtures: recorded with the SDK's record mode and scrubbed. Keys become `TEST-KEY`, links become `https://<host>/fixture/<file>` on the real host name, and ids, emails and customer ids are replaced. A fixture check (`test/fixtures-scrubbed.test.ts`) fails on anything else (spec "Recorded provider fixtures").

### D10. Keys go only to their provider's API host

Premiumize: the key goes only to `www.premiumize.me`, in `Authorization: Bearer`. Its CDN links carry no key and need no header. This meets the rule completely.

TorBox: the key goes to `api.torbox.app` in `Authorization: Bearer`, except `requestdl`, which TorBox accepts only with the key as the `token` query parameter. The plugin calls it through `host.fetch` with `redirect=false`. The finding that changes the picture: **the CDN link that `requestdl` returns carries the API key itself as its `token` parameter, and the CDN refuses the link without it.** So a TorBox descriptor cannot avoid the key:

- it would be in every descriptor URL, so in the `download_files` rows and in what Golpo hands to Android WorkManager and the iOS background session, which both persist requests;
- it would be sent to TorBox's CDN hosts (`*.<region>.tb-cdn.st`), not only to the API host;
- it is TorBox's full account key, not a per-link token. A leak allows full account access until the key is reset.

Options:
- (a) Accept it: TorBox requires it, and the CDN is TorBox's own domain. Mitigations: the plugin never logs links; the host's redaction already hides `token=` values and the registered key by value; the download layer logs host names only; `expiresAt` is 50 minutes, so links are refreshed rather than reused; removing the key in settings does not remove it from rows already queued, so the "Remove" sheet says so.
- (b) Leave TorBox out for now and ship Premiumize, which meets every rule.
- (c) A new contract piece that lets a descriptor name a secret setting to be added as a query parameter at request time, for the file's own host only. This keeps the key out of Golpo's tables but not out of the OS download stores, so it buys little for its cost.

Recommendation: (b) now, and (a) only on the owner's explicit yes (Open Question 1). The specs describe the TorBox route as the owner asked, with this exception written out. Tasks 4.6 and the TorBox part of 4.3 are held until the owner answers. If the answer is no, the lead removes the TorBox option, the key setting and their scenarios.

No descriptor file carries `headers` on either route.

### D11. Tests

- SDK and host: manifest vectors for `secret` (accepted on 1.1, refused on 1.0, refused with a default), `host.settings.secret` behaviour, redaction, absence from `all()`, keychain removal on plugin removal and update, `sha1` checks in the descriptor validator and the verifier, and the refresh equality check.
- Core: the preparing loop on a fake clock (two waits then a descriptor, cancel, the 30 minute cap, no retry time), and the auth-required fix kind.
- App: secret rows (set, replace, remove, blank, masked, accessibility, 200% text), the preparing state and its announcement, and "Plugin settings".
- Plugin: vitest on the SDK harness with recorded, scrubbed fixtures for both providers (cached, uncached add, running, finished, links, bad key, quota, 429, 5xx, size mismatch, missing file, unknown stored id, link on an undeclared host). `make check` makes no live request.
- BDD: feature files for every scenario of the four delta specs and the new capability, `@wip @<task>` until built.

### D12. Owner-run device checklist

On the tablet, with the release-like debug build and the owner's keys:

1. LibriVox detail screen: three new rows, keys "Not set". Paste the TorBox key, Save: "Set". Reopen: the field is empty.
2. Route "TorBox", open "Beacon Second Reader", tap Download: "Preparing download" (or straight "Added to downloads" if it is now cached). It finishes within 30 minutes. Downloads shows 68 files, and the book plays.
3. Same with "Premiumize" and the Premiumize key, on a second LibriVox title that is likely cached (a popular one).
4. Remove the TorBox key, keep route "TorBox", tap Download: "Check this plugin's settings" and "Plugin settings". Switch to "LibriVox (archive.org)", tap Download: the direct download starts.
5. Turn on airplane mode while "Preparing download": an offline message, no crash. Turn it off and tap Download again: it continues without a second add (check the provider's dashboard shows one item).
6. Export the plugin log and a library backup. Search both for the first 6 characters of each key: no match.
7. Remove the LibriVox plugin, then restore built-in plugins: both keys are "Not set".

## Risks / Trade-offs

- [The provider fetches the whole torrent, about 6 times the bytes the listener needs] -> stated in the settings help text ("TorBox fetches the whole archive item"), and it counts against the listener's provider quota. Neither API offers file selection at add.
- [Uncached items take minutes, larger items more than 30 minutes] -> the preparing state, the stored id that makes a later tap continue, and "This is taking longer than usual" with "Try again".
- [The TorBox key travels in one query string to `api.torbox.app`] -> documented by TorBox as the only way. HTTPS only. Never logged by the plugin, and redacted by value and by the `token=` pattern in the host. Never in a descriptor.
- [CDN host names may change] -> the plugin refuses an undeclared link host with a clear message rather than a host-level invalid descriptor. A plugin update adds the host.
- [SHA-1 is weak] -> enough against second preimages from a trusted expected value (D2). The size check stays.
- [A third-party plugin could ask for keys too] -> the consent screen names "Keys you can enter", and the keys reach only the plugin's allowlist. It is the same boundary as any data a plugin handles.
- [Provider terms] -> both providers' APIs are public and meant for third-party clients. The torrents are archive.org's own public-domain items.

## Migration Plan

Additive. The plugin-package delta MODIFIES "Settings schema" of add-plugin-runtime, so this change is archived after add-plugin-runtime. Order: contract and host (group 1), host download behaviour (group 2), settings UI (group 3), plugin (group 4), docs (group 5). LibriVox moves to API 1.1 only in group 4, after the host supports 1.1. Rollback: reverting the plugin leaves the direct route. Secret values left in the keychain are removed with the plugin, or by the update that drops the settings.

## Open Questions

0. (Blocks the TorBox route.) TorBox's CDN links carry the account's API key in the URL, and TorBox requires that (D10). Accept the key in TorBox download URLs, sent to TorBox's CDN and kept in the download rows and the OS download stores, or ship Premiumize only for now? Recommended: Premiumize only now; TorBox after an explicit yes.
1. Contract: add the `secret` setting type and `host.settings.secret` as host API 1.1, which reverses the current rule "secret-typed settings are not allowed"? Recommended: yes (D1). The alternative is OAuth sign-in per provider with the `account` capability, which is more work and needs client registrations.
2. Contract: add the optional `sha1` on download files in the same 1.1? Recommended: yes. It gives both routes archive.org's checksums at no dependency cost. Without it, provider downloads are checked by size only, as the direct route is today.
3. Fallback: is "Plugin settings" (two taps, never silent) enough, or does the owner want a one-tap "Download directly instead"? The one-tap version needs one more contract piece (for example a manifest marker naming the route setting, so the host can switch it for this download). Recommended: two taps now, one-tap later if the device run shows it is missed.
4. Storage of the expected SHA-1: the tagged value in the existing digest column (no schema change, D2), or a new column (schema change)? Recommended: the tagged value.
5. Preparing cap: 30 minutes, then "Try again"? Recommended: yes. A background wait across app restarts would need a persisted pending state like pending acquisitions.
6. Leave the provider's copy in the listener's account after the download? Recommended: yes (D7).
