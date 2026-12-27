# Spec Delta

## Purpose

Defines the first-party Open Library plugin, a metadata-only plugin that looks up book descriptions, authors, dates and covers to enrich imported books, with no source or account capability.

## ADDED Requirements

### Requirement: Package and permissions
The plugin SHALL have id `org.golpo.openlibrary`, declare capability `metadata` only, declare network permissions limited to `openlibrary.org` and `covers.openlibrary.org`, declare `secureStorage: false`, be signed with the first-party key, and pass the plugin-sdk conformance suite for `metadata`.

#### Scenario: Manifest validates
- **WHEN** the package is validated by the app and the SDK
- **THEN** both accept it as first-party with only the metadata capability

#### Scenario: No source capability
- **WHEN** the host looks for plugins that can search or download
- **THEN** Open Library is never offered and `search` and `getDownload` are never called

### Requirement: Bundled and enabled by default
The plugin SHALL be included in every build, and SHALL be installable or restorable offline. The open edition SHALL seed it on first launch, enabled; the store edition SHALL offer it in Settings and install it only when the user chooses it.

#### Scenario: Fresh install
- **WHEN** the open edition first launches
- **THEN** Open Library appears in Settings, Plugins as enabled and first-party

#### Scenario: Disabled plugin does no lookups
- **WHEN** the user disables Open Library and imports a book
- **THEN** no request is made to Open Library and the book keeps its embedded metadata

### Requirement: Lookup by ISBN
When `lookupMetadata` receives an `isbn`, the plugin SHALL query by ISBN (10 or 13, hyphens ignored) and, on a match, return that edition as the first candidate with `confidence` of `1`.

#### Scenario: ISBN match
- **WHEN** the host looks up ISBN `978-0-14-143984-2`
- **THEN** the first candidate is that edition with confidence 1

#### Scenario: Invalid ISBN falls back to text
- **WHEN** the isbn has a bad checksum and a title is present
- **THEN** the plugin ignores the isbn and searches by title and authors

### Requirement: Lookup by title and author
Without a usable ISBN, the plugin SHALL search by title and first author and return at most 10 candidates ordered by descending `confidence`, computed deterministically from normalised title similarity and author agreement.

#### Scenario: Ranked candidates
- **WHEN** the host looks up "Dracula" by "Bram Stoker"
- **THEN** candidates are ordered by confidence and the best exact title and author match is first

#### Scenario: No results
- **WHEN** the search finds nothing
- **THEN** the plugin resolves with an empty candidate list

#### Scenario: Same input, same confidence
- **WHEN** the same lookup runs twice against the same response
- **THEN** both return identical confidence values and order

### Requirement: Candidate fields
Each candidate SHALL carry `id`, `title`, `authors`, and where available `description` (plain text), `publisher`, `releaseDate`, `language`, `series` and an HTTPS `coverUrl`. Description values given as text or as an object with a value field SHALL both be handled.

#### Scenario: Description given as an object
- **WHEN** the work's description is an object with a `value` field
- **THEN** the candidate's description is that text

#### Scenario: Sparse record
- **WHEN** a record lacks publisher and language
- **THEN** the candidate omits those fields and is still returned

### Requirement: Cover lookup
The plugin SHALL provide `coverUrl` using the Open Library covers service at large size when the record has a cover id or ISBN, and SHALL omit `coverUrl` when the record has no cover. It SHALL NOT download image bytes itself.

#### Scenario: Cover available
- **WHEN** a record has a cover id
- **THEN** the candidate's `coverUrl` is an HTTPS URL on `covers.openlibrary.org`

#### Scenario: No cover
- **WHEN** a record has no cover
- **THEN** the candidate has no `coverUrl`

### Requirement: Query privacy
A lookup SHALL send only the title, authors and ISBN supplied by the host in the request, and SHALL NOT send any other library data, device identifiers or custom identifying headers.

#### Scenario: Request content
- **WHEN** a lookup runs for a title and author
- **THEN** the recorded request contains only those values as query parameters

### Requirement: Rate limiting and error mapping
The plugin SHALL map HTTP 429 to `rate-limited` honouring `Retry-After` (default 60 seconds), HTTP 5xx to `network` (the detail in the message only, no reason), transport failure to `network` (reason `offline` as the host reports it), and unparseable responses to `network` (the detail in the message only; a plugin never throws `plugin-fault`). It SHALL send at most 2 requests per lookup.

#### Scenario: Rate limited
- **WHEN** the service answers 429 with `Retry-After: 120`
- **THEN** the plugin rejects with `rate-limited` and `retryAfterSeconds: 120`

#### Scenario: Service error
- **WHEN** the service answers 503
- **THEN** the plugin rejects with `network` and no reason

### Requirement: Offline behaviour and caching
When offline the plugin SHALL reject with `network` reason `offline` unless an identical lookup was answered within the last 24 hours, in which case it SHALL return the cached candidates from plugin storage. Cached entries SHALL be bounded to 200 lookups.

#### Scenario: Offline lookup
- **WHEN** the device is offline and nothing is cached
- **THEN** the plugin rejects with `network` reason `offline` and the book import still completes

#### Scenario: Cached lookup
- **WHEN** the same lookup was answered 2 hours ago and the device is offline
- **THEN** the cached candidates are returned

### Requirement: Recorded fixtures and enrichment flow
The plugin SHALL ship recorded fixtures for ISBN, text, empty, rate-limited and error responses and its tests SHALL run offline. Imported books SHALL be enriched only through candidate choice or automatic matching above the host threshold.

#### Scenario: Offline test run
- **WHEN** the plugin tests run without network
- **THEN** all pass using fixtures

#### Scenario: Low confidence needs the user
- **WHEN** the best candidate has confidence below the host threshold
- **THEN** the book is not changed until the user chooses a candidate
