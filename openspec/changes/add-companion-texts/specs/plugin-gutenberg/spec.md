# Spec Delta

## Purpose

Defines the first-party Project Gutenberg plugin: search of the public catalogue for ebooks and free download descriptors in EPUB, Kindle (MOBI) and plain-text formats, with no account, shipped with the app and enabled by default, as the example `texts` provider.

## ADDED Requirements

### Requirement: Package and permissions
The plugin SHALL have id `org.golpo.gutenberg`, declare the `texts` capability only, declare network permissions limited to `gutenberg.org` and `www.gutenberg.org`, declare `secureStorage: false`, and be signed with the first-party key. It SHALL conform to the plugin-sdk conformance suite for `texts`.

#### Scenario: Manifest validates
- **WHEN** the package is validated by the app and by the SDK
- **THEN** both accept it, with trust level first-party and no secure-storage access in the permission summary

#### Scenario: No audiobook entry points
- **WHEN** the plugin is loaded
- **THEN** the host offers it only for text search and text download, never for audiobook search, sign-in or credits

### Requirement: Bundled and enabled by default
The plugin SHALL be included in every app build, seeded on first launch and enabled by default, and SHALL be restorable through "Restore built-in plugins" without network access.

#### Scenario: Fresh install has Gutenberg
- **WHEN** the app is launched for the first time
- **THEN** Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

#### Scenario: User removes then restores
- **WHEN** the user removes the plugin and taps "Restore built-in plugins" while offline
- **THEN** it is reinstalled from the app bundle and enabled

### Requirement: Search the catalogue
`searchTexts` SHALL query the Project Gutenberg catalogue by title and author text and return items with a stable `id` (the Project Gutenberg ebook number), `title`, `authors`, `language` and `formats`. Paging SHALL use an opaque `nextPage` token and a page size of at most 25. A `language` in the query, or the plugin's language setting, SHALL restrict results.

#### Scenario: Search by title
- **WHEN** the host searches `{ text: 'dracula' }`
- **THEN** items for matching ebooks are returned, each with at least one format

#### Scenario: Search by author
- **WHEN** the host searches `{ text: '', author: 'Bram Stoker' }`
- **THEN** only ebooks credited to that author are returned

#### Scenario: Language restriction
- **WHEN** the host searches with `language: 'de'`
- **THEN** only German-language ebooks are returned

#### Scenario: Next page
- **WHEN** the host requests the `nextPage` token of a full first page
- **THEN** following results are returned without repeating items

### Requirement: Format mapping
The plugin SHALL list for each ebook the formats the catalogue offers, mapped to `epub`, `mobi` (Kindle) and `txt` (plain text, UTF-8 preferred), with `sizeBytes` when the catalogue states it. For `epub` it SHALL choose the variant with images unless the setting "EPUB without images" is on, and SHALL label the variant. Formats it cannot map SHALL be omitted.

#### Scenario: Three formats
- **WHEN** an ebook offers EPUB with images, Kindle and plain text
- **THEN** its item lists `epub` labelled "EPUB with images", `mobi` labelled "Kindle (MOBI)" and `txt` labelled "Plain text"

#### Scenario: Images turned off
- **GIVEN** the setting "EPUB without images" is on
- **WHEN** the same ebook is searched
- **THEN** `epub` is labelled "EPUB without images" and its descriptor points to that variant

#### Scenario: Unmappable format only
- **WHEN** an ebook offers only formats outside EPUB, MOBI and TXT
- **THEN** it is not returned

### Requirement: Authors and language data
Author names SHALL be converted from "Surname, Forename" to "Forename Surname", with life dates removed, and multiple authors listed in catalogue order. The `language` SHALL be the BCP 47 code of the first listed language, and ebooks with several languages SHALL carry the first only. Missing author data SHALL yield an empty `authors` list.

#### Scenario: Name conversion
- **WHEN** the catalogue lists "Stoker, Bram, 1847-1912"
- **THEN** the item's author is "Bram Stoker"

#### Scenario: Anonymous work
- **WHEN** the catalogue gives no author
- **THEN** `authors` is empty and the item is still returned

#### Scenario: Language code
- **WHEN** the catalogue lists the language as "en"
- **THEN** the item's `language` is `en`

### Requirement: Text download descriptors
`getTextDownload(id, format)` SHALL return one file descriptor with an HTTPS URL on the declared domains, `format`, `sizeBytes` when known and no `contentKey`. Requesting a format the ebook does not offer SHALL reject with `not-entitled` reason `not-found`. No account is needed and no checksum SHALL be invented.

#### Scenario: EPUB descriptor
- **WHEN** the host requests `getTextDownload('345', 'epub')`
- **THEN** it receives one HTTPS file URL on `www.gutenberg.org`, `format: 'epub'`, a size when known and no content key

#### Scenario: Format not offered
- **WHEN** the host requests `mobi` for an ebook that has none
- **THEN** the plugin rejects with `not-entitled` reason `not-found`

#### Scenario: Unknown ebook
- **WHEN** the id no longer exists in the catalogue
- **THEN** the plugin rejects with `not-entitled` reason `not-found`

### Requirement: Respectful use of the site
The plugin SHALL identify itself with an `User-Agent` naming Golpo, the app version and the plugin id, SHALL space its requests to Project Gutenberg by at least 2 seconds, SHALL send at most 2 requests per entry-point call, and SHALL cache search and detail responses for up to 1 hour to avoid repeat requests.

#### Scenario: Identifying client
- **WHEN** the plugin makes a request
- **THEN** the request carries a `User-Agent` of the form `Golpo/<version> (plugin org.golpo.gutenberg)`

#### Scenario: Burst of searches
- **WHEN** the host issues two searches in quick succession
- **THEN** the second request to the site starts at least 2 seconds after the first

#### Scenario: Repeated query
- **WHEN** the same search is repeated within an hour
- **THEN** the cached result is returned without contacting the site

### Requirement: Site policy compliance
The plugin SHALL only use the catalogue and file locations that Project Gutenberg's published policy for automated access permits, SHALL NOT scrape its human-facing pages, and SHALL stop making catalogue requests when the site answers with a block or policy response until the user retries manually.

#### Scenario: Block response
- **WHEN** the site answers 403 to a catalogue request
- **THEN** the plugin rejects with `rate-limited` reason `blocked` with `retryAfterSeconds` of 3600 and sends no further catalogue request in that window

#### Scenario: Only declared endpoints
- **WHEN** the plugin tests run against recorded fixtures
- **THEN** every request URL matches the documented catalogue and file endpoints and nothing else

### Requirement: Empty and malformed responses
The plugin SHALL treat "no ebooks found" as an empty result set, drop individual malformed records and log the drop, and reject with `plugin-fault` reason `bad-response` when a response cannot be parsed.

#### Scenario: No matches
- **WHEN** the catalogue returns no entries
- **THEN** `searchTexts` resolves with empty `items` and no `nextPage`

#### Scenario: One malformed entry
- **WHEN** one of ten entries lacks a title
- **THEN** nine items are returned and the drop is logged

#### Scenario: HTML error page
- **WHEN** the site returns an HTML error page with status 200
- **THEN** the plugin rejects with `plugin-fault` reason `bad-response`

### Requirement: Error mapping
HTTP 429 and 503 SHALL map to `rate-limited` honouring `Retry-After` (default 60 seconds), other 5xx to `network` reason `server-error`, 404 on a download to `not-entitled` reason `not-found`, and transport failures to `network` with the host's reason.

#### Scenario: Slow down
- **WHEN** the site answers 429 with `Retry-After: 30`
- **THEN** the plugin rejects with `rate-limited` and `retryAfterSeconds: 30`

#### Scenario: Server error
- **WHEN** the site answers 500
- **THEN** the plugin rejects with `network` reason `server-error`

#### Scenario: Offline
- **GIVEN** the device is offline and no cached result exists
- **WHEN** a search is made
- **THEN** the plugin rejects with `network` reason `offline`

### Requirement: Offline cache
Search results from the last hour SHALL be served from plugin storage when the device is offline, kept within the 1 MB plugin quota, evicting the oldest entries first.

#### Scenario: Cached search offline
- **GIVEN** the device is offline and the same search ran 5 minutes ago
- **WHEN** the search is repeated
- **THEN** the cached results are returned

#### Scenario: Quota respected
- **WHEN** the cache would exceed the plugin's storage quota
- **THEN** the oldest cached searches are removed and no quota error reaches the host

### Requirement: Settings
The plugin SHALL declare settings `epubImages` (boolean "EPUB without images", default off) and `language` (enum "Language": Any, English, French, German, Spanish, Italian, Dutch, Portuguese; default Any), shown in plugin settings and applied to searches and descriptors.

#### Scenario: Defaults
- **WHEN** the plugin is installed
- **THEN** the settings screen shows "EPUB without images" off and "Language" Any

#### Scenario: Setting applied
- **WHEN** the user sets Language to German
- **THEN** subsequent searches are restricted to German unless the query names a language

### Requirement: Attribution and unmodified files
Results SHALL name "Project Gutenberg" as the source and the detail text SHALL state that the ebook is in the public domain in the United States. Downloaded files SHALL be stored unmodified, including the Project Gutenberg licence text they carry.

#### Scenario: Attribution shown
- **WHEN** a result is displayed in the Link a text screen
- **THEN** it shows the source "Project Gutenberg" and the public-domain note

#### Scenario: File unchanged
- **WHEN** a downloaded file is linked
- **THEN** its stored bytes match the downloaded bytes

### Requirement: Fixture-based tests and journey
The plugin SHALL ship recorded HTTP fixtures for search, empty search, formats, 429, 403, 500 and malformed responses, and its tests SHALL run in CI without network access. The journey (search, choose audiobook, download, link, match, read) SHALL run against these fixtures.

#### Scenario: Tests run offline
- **WHEN** the plugin tests run on a machine without network
- **THEN** all pass using fixtures only

#### Scenario: Gutenberg journey
- **WHEN** the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab
- **THEN** the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1
