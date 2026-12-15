# Spec Delta

## Purpose

Defines the first-party LibriVox plugin: search, details and free per-chapter download descriptors for the public-domain LibriVox catalogue, with no account, shipped with the app and enabled by default.

## ADDED Requirements

### Requirement: Package and permissions
The plugin SHALL have id `org.golpo.librivox`, declare capabilities `search` and `source` only, declare network permissions limited to `librivox.org`, `archive.org`, `*.archive.org`, `*.us.archive.org` and `*.ca.archive.org` (the archive's download servers, such as `dn720001.ca.archive.org`, are two labels below `archive.org`, which a single-level wildcard does not match), declare `secureStorage: false`, and be signed with the first-party key. It SHALL conform to the plugin-sdk conformance suite.

#### Scenario: Manifest validates
- **WHEN** the package is validated by the app and by the SDK
- **THEN** both accept it, with trust level first-party and no secure-storage access in the permission summary

#### Scenario: Archive download redirect is allowed
- **WHEN** a file URL on `archive.org` redirects to `https://dn720001.ca.archive.org/...`
- **THEN** the host's per-hop check accepts the redirect because `*.ca.archive.org` is declared

#### Scenario: No account entry points
- **WHEN** the plugin is loaded
- **THEN** the host offers no sign-in, credits or purchase options for it

### Requirement: Bundled and enabled by default
The LibriVox plugin SHALL be included in every app build, seeded on first launch and enabled by default, and SHALL be restorable through "Restore built-in plugins" without network access.

#### Scenario: Fresh install has LibriVox
- **WHEN** the app is launched for the first time
- **THEN** LibriVox appears in Settings, Plugins as enabled and first-party

#### Scenario: User disables then restores
- **WHEN** the user removes LibriVox and taps "Restore built-in plugins" while offline
- **THEN** LibriVox is reinstalled from the app bundle and enabled

### Requirement: Search the catalogue
`search` SHALL query the LibriVox audiobooks feed by title or author and return items with a stable `id` (the LibriVox book id), `title`, `authors`, `narrators` (readers), `durationSeconds` where known, an HTTPS `coverUrl` where known, and `availability` of `free`. Paging SHALL use an opaque `nextPage` token and a page size of at most 20.

#### Scenario: Search by title
- **WHEN** the host searches `{ text: 'dracula' }`
- **THEN** it receives items for the matching LibriVox recordings, each with availability `free`

#### Scenario: Search by author
- **WHEN** the host searches `{ text: '', author: 'Bram Stoker' }`
- **THEN** only recordings credited to that author are returned

#### Scenario: Next page
- **WHEN** the first page returned a `nextPage` token and the host requests it
- **THEN** the following results are returned without repeating items from the first page

### Requirement: Empty and malformed catalogue responses
The plugin SHALL treat the catalogue's "not found" response as an empty result set rather than an error, SHALL drop individual malformed records, and SHALL reject with `network` (the detail in the message only, no reason) when the response is not parseable.

#### Scenario: No matches
- **WHEN** the catalogue answers that no audiobooks were found
- **THEN** `search` resolves with an empty `items` list and no `nextPage`

#### Scenario: One malformed record
- **WHEN** one of ten records lacks a title
- **THEN** nine items are returned and the drop is logged

#### Scenario: Response is not JSON
- **WHEN** the catalogue returns an HTML error page with status 200
- **THEN** the plugin rejects with `network` and no reason

### Requirement: Details
`getDetails(id)` SHALL return the search fields plus `description` (plain text, markup removed), `language`, `releaseDate` where known, `chapters` with titles and durations from the recording's sections, and `acquireMethods` of `['free']`. A recording that no longer exists SHALL reject with `not-entitled` reason `not-found`.

#### Scenario: Details with chapters
- **WHEN** the host requests details for a recording with 12 sections
- **THEN** it receives 12 chapters with titles and durations and the plain-text description

#### Scenario: Unknown recording
- **WHEN** the id no longer exists in the catalogue
- **THEN** the plugin rejects with `not-entitled` reason `not-found`

### Requirement: Free download descriptors
`getDownload(id)` SHALL return a descriptor with one file per chapter in order, each an HTTPS MP3 URL on the declared archive domains with `mimeType` `audio/mpeg` and `sizeBytes` taken from the archive's file metadata, plus `chapters` matching the files. The descriptor SHALL have no `contentKey`. No account is needed. A plugin never throws `plugin-fault`, so a recording whose sections are not all in the archive rejects with `not-entitled` (a lasting state of that title, not a transient failure like `network`) with the detail in the message.

#### Scenario: Per-chapter files
- **WHEN** the host requests the download for a 12-section recording
- **THEN** it receives 12 ordered file entries with sizes and 12 chapter titles and no content key

#### Scenario: File without a known size
- **WHEN** the archive lists no size (or a zero or unparseable size) for one section
- **THEN** the plugin rejects with `not-entitled` (no reason) and a message that names the file without a known size, because the host requires `sizeBytes` on every file and the plugin never invents a value

#### Scenario: Section missing from the archive
- **WHEN** a section's audio file cannot be found in the archive metadata
- **THEN** the plugin rejects with `not-entitled` (no reason) and a message that names the incomplete recording instead of returning a partial descriptor

### Requirement: Rate limiting and politeness
The sandbox has no timers, so the plugin SHALL keep the time of its last catalogue request in `host.storage`, and an entry-point call that would send a request less than 1 second after it SHALL reject with `rate-limited` and `retryAfterSeconds: 1`, unless the response cache can answer it without a request. Requests inside one call are not spaced. The plugin SHALL map HTTP 429 or 503 to `rate-limited` honouring a `Retry-After` header (default 60 seconds), and SHALL send at most 3 requests for any single entry-point call.

#### Scenario: Server asks to slow down
- **WHEN** the catalogue answers 429 with `Retry-After: 30`
- **THEN** the plugin rejects with `rate-limited` and `retryAfterSeconds: 30`

#### Scenario: Burst of searches
- **WHEN** the host issues two searches in quick succession
- **THEN** the second search rejects with `rate-limited` and `retryAfterSeconds: 1` and sends no request to the catalogue

### Requirement: Error mapping and offline behaviour
Transport failures SHALL propagate as the host made them (`network` with the host's reason), HTTP 5xx SHALL map to `network` with the detail in the message only (no reason), and HTTP 404 on details to `not-entitled` reason `not-found`. The plugin sets no reason other than `not-found`. Catalogue responses SHALL be cached in `host.storage`, keyed by request URL, for 10 minutes within the storage quota (the oldest entries evicted first), and a cached response under 10 minutes old SHALL be served without a request, so a device that is offline gets the cached answer of a recent request.

#### Scenario: Server error
- **WHEN** the catalogue answers 500
- **THEN** the plugin rejects with `network` and no reason

#### Scenario: Offline with a cached search
- **WHEN** the device is offline and the same search ran 5 minutes ago
- **THEN** the cached results are returned

#### Scenario: Offline without cache
- **WHEN** the device is offline and there is no cached result
- **THEN** the plugin rejects with `network` reason `offline`

### Requirement: Public-domain attribution
Details SHALL state that the recording is in the public domain and read by volunteers, name the readers, and include the LibriVox page URL in the description text so the source is attributable.

#### Scenario: Attribution shown
- **WHEN** details are returned for a recording
- **THEN** the description ends with a line naming the readers, the public-domain notice and the LibriVox page link

### Requirement: Recorded-fixture test coverage and journey
The plugin SHALL ship recorded HTTP fixtures covering search, empty search, details, archive metadata, 429, 500 and malformed responses, and its tests SHALL run in CI without network access. The end-to-end journey (search, details, download descriptor, download, appears in library, plays) SHALL run against these fixtures.

#### Scenario: Tests run offline
- **WHEN** the plugin tests run on a machine without network
- **THEN** all pass using fixtures only

#### Scenario: LibriVox journey
- **WHEN** the end-to-end job searches "dracula", opens a result, downloads it and opens it from the library
- **THEN** the book is listed with its chapters and playback starts, with the audio served from the fixture server
