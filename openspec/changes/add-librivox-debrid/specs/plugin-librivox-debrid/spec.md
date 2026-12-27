# Spec Delta

## Purpose

Lets the LibriVox plugin download a recording through the listener's own TorBox or Premiumize account. The provider fetches the archive.org item's own torrent and serves the files over HTTPS. The plugin picks the same files as the direct route, and the host checks them against archive.org's sizes.

## ADDED Requirements

### Requirement: Download route and key settings
The LibriVox manifest SHALL declare API `1.3` and three settings, in this order: `downloadRoute` (label "Download from", type `enum`, options `direct` "LibriVox (archive.org)", `torbox` "TorBox", `premiumize` "Premiumize", default `direct`), `torboxApiKey` (label "TorBox API key", type `secret`) and `premiumizeApiKey` (label "Premiumize API key", type `secret`). The route SHALL be read at every `getDownload` call. Search and details SHALL NOT depend on the route.

#### Scenario: Fresh install downloads directly
- **WHEN** the plugin is installed and the user never opens its settings
- **THEN** `getDownload` returns archive.org URLs exactly as before this change

#### Scenario: Settings shown in order
- **WHEN** the user opens the LibriVox detail screen
- **THEN** the settings rows read "Download from: LibriVox (archive.org)", "TorBox API key: Not set" and "Premiumize API key: Not set"

### Requirement: Chosen provider without a key
When the route names a provider whose key is not set, `getDownload` SHALL make no request to that provider or to archive.org and SHALL reject with `auth-required`, with the message "No TorBox API key is set" or "No Premiumize API key is set". It SHALL NOT fall back to the direct route.

#### Scenario: TorBox chosen, no key
- **WHEN** the route is `torbox`, `torboxApiKey` is not set, and the host calls `getDownload`
- **THEN** it rejects with `auth-required`, no request is made, and the book screen offers "Plugin settings"

#### Scenario: Other provider's key does not count
- **WHEN** the route is `premiumize`, only `torboxApiKey` is set, and the host calls `getDownload`
- **THEN** it rejects with `auth-required` and makes no request to TorBox

### Requirement: Same files as the direct route
With any route, `getDownload` SHALL choose the files with the direct route's rules (each section's `listen_url` file, else the 64 kbps MP3 with the section number) from `https://archive.org/metadata/<identifier>`. It SHALL take each file's `sizeBytes` from that metadata, never from the provider, and SHALL return the files in section order with the same chapters. A route SHALL NOT change the number, order or sizes of the files, so a refresh after the user changes the route is accepted. No checksum is sent on any route.

#### Scenario: Direct route unchanged
- **WHEN** the route is `direct`
- **THEN** each descriptor file carries its archive size and no checksum, exactly as before this change

#### Scenario: Provider route returns the same files
- **WHEN** the route is `torbox` and the provider has the item ready
- **THEN** the descriptor lists the same 64 kbps files, in the same order, with the same sizes as the direct descriptor, and only the URLs differ

#### Scenario: Provider's copy disagrees with the archive
- **WHEN** the provider lists a chosen file with a size different from the archive metadata
- **THEN** `getDownload` rejects with `network` and the message "TorBox's copy does not match archive.org"

#### Scenario: Provider's copy lacks a file
- **WHEN** a chosen file is missing from the provider's file list after the provider says the item is ready
- **THEN** `getDownload` rejects with `not-entitled` and a message naming the missing file

### Requirement: Handing the archive torrent to the provider
With a provider route, `getDownload` SHALL look in `host.storage` for the provider's id of this item. If it has none, it SHALL ask the provider whether the torrent (by its BitTorrent info hash) is already in the account or cached. If not, it SHALL fetch `https://archive.org/download/<identifier>/<identifier>_archive.torrent` and upload it to the provider, and then store the provider's id under the item identifier. It SHALL add a torrent at most once per item while the stored id is valid. The torrent SHALL come only from the archive item that the LibriVox record names.

#### Scenario: Cached at the provider
- **WHEN** the route is `premiumize` and the provider already has the item ready
- **THEN** `getDownload` returns a descriptor in this call without uploading a torrent

#### Scenario: Not yet at the provider
- **WHEN** the route is `torbox` and the provider has never seen the item
- **THEN** the plugin uploads the archive's torrent once, stores the provider's id, and rejects with `rate-limited` and `retryAfterSeconds` 30

#### Scenario: Asking again does not add again
- **WHEN** the host calls `getDownload` again for an item whose provider id is stored and whose transfer is still running
- **THEN** the plugin only reads the status, adds nothing, and rejects with `rate-limited`

#### Scenario: Stored id no longer exists
- **WHEN** the stored provider id is unknown to the provider (the user deleted it)
- **THEN** the plugin forgets it and goes through the add step again in the same call

### Requirement: Not ready yet
While the provider's copy is not complete, `getDownload` SHALL reject with `rate-limited`, `retryAfterSeconds` 30, and a message with the provider's progress such as "Preparing at TorBox: 42%". From plugin API 1.2 it SHALL also pass the `preparing` detail: `provider` the label of the route's `downloadRoute` option ("TorBox" or "Premiumize"); `stage` `queued` while the provider has accepted the transfer but moves nothing (TorBox `queued`, `metaDL`, `checkingResumeData` or `stalled…`; Premiumize `queued`), with a `progress` only when TorBox is `stalled…` after it has fetched a part (above 0), `fetching` while it downloads (TorBox `downloading`; Premiumize `running` without an upload message), and `finalising` once fetched but not yet ready (TorBox `download_finished` true with `download_present` false; Premiumize `running` with a "File n of m uploaded" message); `progress` the provider's own fraction from 0 to 1 when it gives one and the stage is `fetching`, or the fetch is stopped part way as above. The detail SHALL carry nothing else: never a provider message, URL, id, ETA, speed or key. When the provider reports the transfer as failed or stays at no progress for more than 10 minutes, `getDownload` SHALL reject with `network` and the message "TorBox could not fetch this recording", and SHALL forget the stored id.

#### Scenario: Progress reported
- **WHEN** the provider's transfer is at 42%
- **THEN** `getDownload` rejects with `rate-limited`, `retryAfterSeconds` 30, and a message that contains "42%"

#### Scenario: TorBox finished but still copying
- **WHEN** TorBox reports `download_finished` true and `download_present` false
- **THEN** `getDownload` rejects with `rate-limited` and `retryAfterSeconds` 30, because the copy is not ready yet

#### Scenario: Premiumize progress and name reported
- **WHEN** the route is `premiumize` and Premiumize reports the transfer `running` at progress 0.4 with the message "from 0 peer"
- **THEN** `getDownload` rejects with `rate-limited`, `retryAfterSeconds` 30 and `preparing` provider "Premiumize", progress 0.4 and stage "fetching"

#### Scenario: TorBox progress and name reported
- **WHEN** the route is `torbox` and TorBox reports `download_state` "downloading" at progress 0.4
- **THEN** `getDownload` rejects with `rate-limited` and `preparing` provider "TorBox", progress 0.4 and stage "fetching"

#### Scenario: TorBox copying reported as finalising
- **WHEN** the route is `torbox` and TorBox reports `download_finished` true and `download_present` false
- **THEN** the `preparing` detail is provider "TorBox" and stage "finalising", with no progress

#### Scenario: Premiumize copying reported as finalising
- **WHEN** the route is `premiumize` and Premiumize reports the transfer `running` with the message "File 2 of 3 uploaded"
- **THEN** the `preparing` detail is provider "Premiumize" and stage "finalising", with no progress

#### Scenario: Queued transfer reported as queued
- **WHEN** the route is `premiumize` and Premiumize reports the transfer `queued`
- **THEN** the `preparing` detail is provider "Premiumize" and stage "queued", with no progress

#### Scenario: TorBox transfer stalled part way keeps its figure
- **WHEN** the route is `torbox` and TorBox reports `download_state` "stalled (no seeds)" at progress 0.936
- **THEN** `getDownload` rejects with `rate-limited`, `retryAfterSeconds` 30 and `preparing` provider "TorBox", progress 0.936 and stage "queued"

#### Scenario: Preparing detail carries nothing else
- **WHEN** `getDownload` rejects with a `preparing` detail in any fixture flow
- **THEN** the detail has only the members provider, progress and stage, its provider is an option label of the manifest's `downloadRoute` setting, and no value in it contains the key, a URL, a provider id or a provider message

#### Scenario: Provider transfer failed
- **WHEN** the provider reports the transfer as failed
- **THEN** `getDownload` rejects with `network` and the stored id is removed

### Requirement: Provider links in the descriptor
When the provider's copy is ready, the descriptor SHALL carry one HTTPS URL per chosen file, exactly as the provider's API handed it out in answer to this call, an `expiresAt` 50 minutes after the call, and no `headers`. A Premiumize descriptor SHALL never contain the API key. A TorBox descriptor carries the key only as the `token` query parameter that TorBox's download hosts require (owner decision of 2026-12-23). The link may be on any public server (owner decision of 2026-12-27). Before returning, the plugin SHALL check that every link is `https` on port 443, has no user part and names a public host: no IP address in any spelling, no single label and no local or reserved name. Any other link SHALL make `getDownload` reject with `network` and the message "TorBox returned a link that is not usable" (or "Premiumize ..."), and SHALL write one `warn` log entry with no part of the link. Provider requests SHALL NOT use the plugin's response cache.

#### Scenario: Ready descriptor
- **WHEN** the provider's copy is ready
- **THEN** every file URL is one the provider handed out, `expiresAt` is set, no file has headers, and with Premiumize no URL contains the key

#### Scenario: Link expired before a file starts
- **WHEN** the host refreshes a provider descriptor after `expiresAt`
- **THEN** the plugin asks the provider for fresh links and returns the same files with new URLs

#### Scenario: Link on a server nobody listed
- **WHEN** TorBox returns a link on `node-3.cdn-of-the-day.net`, which no named entry of the manifest covers
- **THEN** the descriptor carries that link, and the plugin itself sends no request to that server

#### Scenario: Unsafe provider link refused
- **WHEN** TorBox returns a link with plain `http`, port 8443, a user part, an IP address or a `.local` name
- **THEN** `getDownload` rejects with `network` and "TorBox returned a link that is not usable", the activity log has one warn entry with no part of the link, and no descriptor is returned

#### Scenario: Provider answers are not cached
- **WHEN** a TorBox flow runs from add to ready
- **THEN** no `host.storage` key or value written by the plugin contains the key or a download link

### Requirement: Provider error mapping
The plugin SHALL map provider answers to host codes as follows: an invalid or expired key to `auth-required` with "TorBox did not accept the API key" or "Premiumize did not accept the API key"; an account without an active plan, a used-up fair-use or download quota, or a full slot limit to `not-entitled` with the provider's reason in plain words; HTTP 429 or a provider rate-limit code to `rate-limited` with the provider's `Retry-After` (30 seconds when absent); a 5xx, an unreadable answer or an answer of the wrong shape to `network`. It SHALL NEVER put the key, a download link, a request URL or the provider's account details in a message or a log entry.

#### Scenario: Bad TorBox key
- **WHEN** TorBox answers 401 with `BAD_TOKEN`
- **THEN** `getDownload` rejects with `auth-required` and "TorBox did not accept the API key"

#### Scenario: Bad Premiumize key
- **WHEN** Premiumize answers status `error` with code `authentication_failed`
- **THEN** `getDownload` rejects with `auth-required` and "Premiumize did not accept the API key"

#### Scenario: Quota used up
- **WHEN** Premiumize answers status `error` with code `account_limit_reached`
- **THEN** `getDownload` rejects with `not-entitled` and a message that says the Premiumize account limit is reached

#### Scenario: Provider rate limit
- **WHEN** TorBox answers 429 with `Retry-After: 45`
- **THEN** `getDownload` rejects with `rate-limited` and `retryAfterSeconds` 45

#### Scenario: Provider offline
- **WHEN** the provider's API cannot be reached
- **THEN** `getDownload` rejects with the host's `network` error, unchanged

### Requirement: No silent fallback
The plugin SHALL NOT switch to the direct route when a provider fails. A failure SHALL reach the listener with the host's text for its code and the actions "Try again" and "Plugin settings", where the listener can choose "LibriVox (archive.org)" and tap Download again.

#### Scenario: Provider fails, direct not used
- **WHEN** the route is `torbox` and TorBox answers 500 to every request
- **THEN** `getDownload` rejects with `network` and makes no request for archive.org file URLs

### Requirement: Named hosts for the plugin's own requests
The manifest SHALL name every host the plugin uses itself, and SHALL add `*` for the download links that TorBox and Premiumize hand out. One function of the plugin SHALL decide which host may be used. It SHALL allow a host outside the named entries only for a link that a provider's API has just handed out. Every request the plugin sends (search, details, archive.org, both provider APIs) and every direct archive.org file URL SHALL stay on the named hosts. A request to another host SHALL be stopped before it is sent, and an answer that a redirect fetched from another host SHALL NOT be used.

#### Scenario: Own requests stay on the named hosts
- **WHEN** a TorBox download runs from `getDownload` to a verified file
- **THEN** every request the plugin sent went to a host its manifest names

### Requirement: Keys go only to their provider
The plugin SHALL send the Premiumize key only to `www.premiumize.me`, and the TorBox key only to `api.torbox.app`, over HTTPS through `host.fetch`, in the `Authorization: Bearer` header wherever the provider accepts it. TorBox `requestdl` takes the key only as its `token` query parameter; the plugin SHALL call it with `redirect=false` and SHALL never return the API permalink. Beyond that, the TorBox key leaves the plugin only inside the TorBox download links of the descriptor, and the host sends each one only to the server that the link names. A redirect of such a link SHALL stay inside the link's own registrable domain (add-librivox-debrid, "Files whose address carries a secret"). A Premiumize link that holds the key in any encoding the plugin knows SHALL be refused.

#### Scenario: Premiumize key never sent to a CDN
- **WHEN** a Premiumize download runs from `getDownload` to a verified file
- **THEN** no request to a CDN host carries the key in its URL or headers

#### Scenario: TorBox key only to TorBox and the server of its link
- **WHEN** a TorBox download runs from `getDownload` to a verified file
- **THEN** every request that carries the key goes to `api.torbox.app`, and each file link is one TorBox handed out

#### Scenario: No TorBox permalink in a descriptor
- **WHEN** a TorBox descriptor is returned
- **THEN** no file URL is on `api.torbox.app`

#### Scenario: Key never sent to archive.org
- **WHEN** the plugin fetches archive.org metadata or the torrent file during a provider download
- **THEN** that request carries no `Authorization` header and no key

### Requirement: Recorded provider fixtures
The plugin's tests SHALL run on recorded, scrubbed fixtures for both providers (account check, cache check, add, status running, status ready, file list, download links, bad key, quota, 429, 5xx) and SHALL make no live request in `make check`. Every key in a fixture, as a Bearer value, a `token=` parameter of an API URL or of a TorBox download link, or an `apikey=` parameter, SHALL be the fixed placeholder `TEST-KEY`. A fixture check SHALL fail on any other such value, on any run of 20 or more letters, digits or hyphens after `token=`, on an email address, and on a customer or account id.

#### Scenario: Fixture scrub check
- **WHEN** a fixture file contains a TorBox download link with a real-looking token
- **THEN** the fixture check fails and names the file

#### Scenario: Placeholder token accepted
- **WHEN** every TorBox link in the fixtures carries `token=TEST-KEY`
- **THEN** the fixture check passes

#### Scenario: Provider flow on fixtures
- **WHEN** the plugin's tests run the TorBox and Premiumize flows on the fixtures
- **THEN** they pass with no network access
