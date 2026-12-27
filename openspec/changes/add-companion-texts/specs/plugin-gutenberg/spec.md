# Spec Delta

## Purpose

Defines the first-party Project Gutenberg plugin, a demonstration of how a `texts` plugin is built: it searches a frozen copy of Gutenberg's public-domain catalogue that ships inside the plugin, downloaded once and never refreshed, and returns free download descriptors in EPUB, Kindle (MOBI) and plain-text formats, with no account. It is bundled and enabled by default in development builds and is in no finished version of Golpo (owner decision of 2026-12-27).

## ADDED Requirements

### Requirement: Package and permissions
The plugin SHALL have id `org.golpo.gutenberg`, declare the `texts` capability only, declare network permissions limited to `www.gutenberg.org` (plus exactly the file host that the one manual file-host check recorded, if Gutenberg serves files from another host), declare `secureStorage: false`, and be signed with the first-party key. It SHALL conform to the plugin-sdk conformance suite for `texts`. The whole package SHALL stay within 2.5 MiB uncompressed, half the host's 5 MiB package limit.

#### Scenario: Manifest validates
- **WHEN** the package is validated by the app and by the SDK
- **THEN** both accept it, with trust level first-party and no secure-storage access in the permission summary

#### Scenario: No audiobook entry points
- **WHEN** the plugin is loaded
- **THEN** the host offers it only for text search and text download, never for audiobook search, sign-in or credits

### Requirement: Bundled in development builds and enabled by default
The plugin SHALL be bundled in every debug and profile build as an example, and SHALL be installable or restorable there without network access. A development build of the open edition SHALL seed it on first launch, enabled; one of the store edition SHALL offer it in Settings and install it only when the user chooses it. No finished version of Golpo, of either edition, SHALL hold, list, offer or install the plugin from its bundle, by a fixed rule and whatever its contact, its access policy review or the signing key says: a release bundle SHALL leave it out, the owner's key SHALL never sign it, the check of the committed bundle SHALL refuse it once the app holds the owner's key, and a release build SHALL ignore it even if its package were there. Its id SHALL stay reserved for Golpo's own key. The plugin's User-Agent contact SHALL never be an email address.

#### Scenario: Fresh install has Gutenberg
- **WHEN** a development build of the open edition is launched for the first time
- **THEN** Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

#### Scenario: User removes then restores
- **WHEN** the user of a development build removes the plugin and taps "Restore built-in plugins" while offline
- **THEN** it is reinstalled from the app bundle and enabled

#### Scenario: Finished versions never hold Gutenberg
- **GIVEN** the contact is Golpo's public GitHub page, the access policy review is signed and the signing key counts as a production key
- **WHEN** the bundling step packs the plugins of a finished version
- **THEN** the bundle holds no Project Gutenberg package and its index does not list it

#### Scenario: Finished build ignores a Gutenberg package
- **GIVEN** a finished build whose bundle holds a signed Project Gutenberg package
- **WHEN** it is launched for the first time
- **THEN** Project Gutenberg is neither installed nor offered

#### Scenario: Email address as contact is refused
- **WHEN** the contact is an email address
- **THEN** the bundling step refuses the plugin and bundles nothing

### Requirement: Frozen catalogue
The plugin SHALL carry a slim index of Project Gutenberg's catalogue file `pg_catalog.csv`, generated once by the plugin's generator script from exactly one download and never refreshed. The index SHALL keep only items of type Text whose first language is one of the language setting's options, with ebook number, title, authors and first language, and SHALL stay within 2,000,000 bytes. A provenance file SHALL record the download date, the source URL, the row counts (read, kept, dropped per reason, kept per language) and the sha256 of both the source file and the index. The plugin SHALL never request or store the catalogue at run time.

#### Scenario: Index matches its provenance
- **WHEN** the plugin's tests check the shipped index
- **THEN** its sha256 equals the one recorded in the provenance file, its size is at most 2,000,000 bytes and its date equals the provenance date

#### Scenario: Only text items kept
- **WHEN** the generator reads a catalogue that also lists sound, image and data items
- **THEN** only the items of type Text are in the index and the others are counted as dropped in the provenance

#### Scenario: One malformed entry
- **WHEN** the generator reads ten text rows of which one lacks a title
- **THEN** the index holds the nine others and the provenance counts one row dropped for a missing title

#### Scenario: Catalogue is never refreshed
- **WHEN** the host calls `searchTexts` and `getTextDownload` repeatedly over 30 days of clock time
- **THEN** the plugin sends no request and writes nothing to its storage

### Requirement: Frozen catalogue notice
The plugin SHALL tell the listener plainly that it is a demonstration searching a frozen copy of the catalogue: its description SHALL say "Demonstration plugin", that the catalogue copy is frozen and never updated, and the date the copy was taken.

#### Scenario: Frozen catalogue notice
- **WHEN** the plugin's description is shown in plugin settings
- **THEN** it says it is a demonstration plugin searching a frozen copy of the Project Gutenberg catalogue that is never updated, with the date of the copy

### Requirement: Search the frozen catalogue
`searchTexts` SHALL search the frozen index inside the sandbox by title and author text, without any network request, and return items with a stable `id` (the Project Gutenberg ebook number), `title`, `authors`, `language` and `formats`. Matching SHALL ignore case and diacritics and require every query word; titles starting with the query SHALL come first, then ebook number order. Paging SHALL use an opaque `nextPage` token and a page size of at most 25. A `language` in the query, or the plugin's language setting, SHALL restrict results. A search SHALL finish within 500 ms on the first call after a load and within 50 ms afterwards on the shipped index.

#### Scenario: Search by title
- **WHEN** the host searches `{ text: 'dracula' }`
- **THEN** items for matching ebooks are returned, each with at least one format, and no request is made

#### Scenario: Search by author
- **WHEN** the host searches `{ text: '', author: 'Bram Stoker' }`
- **THEN** only ebooks credited to that author are returned

#### Scenario: Language restriction
- **WHEN** the host searches with `language: 'de'`
- **THEN** only German-language ebooks are returned

#### Scenario: Next page
- **WHEN** the host requests the `nextPage` token of a full first page
- **THEN** following results are returned without repeating items

#### Scenario: Search while offline
- **GIVEN** the device is offline
- **WHEN** the host searches `{ text: 'dracula' }`
- **THEN** the same results as online are returned and no request is attempted

#### Scenario: No matches
- **WHEN** no ebook in the frozen index matches the query
- **THEN** `searchTexts` resolves with empty `items` and no `nextPage`

### Requirement: Format mapping
The plugin SHALL offer every ebook of the index in `epub`, `mobi` (Kindle) and `txt` (plain text, UTF-8), following Project Gutenberg's file naming for the ebook number, without `sizeBytes` (the catalogue file states none). For `epub` it SHALL choose the variant with images unless the setting "EPUB without images" is on, and SHALL label the variant.

#### Scenario: Three formats
- **WHEN** an ebook offers EPUB with images, Kindle and plain text
- **THEN** its item lists `epub` labelled "EPUB with images", `mobi` labelled "Kindle (MOBI)" and `txt` labelled "Plain text"

#### Scenario: Images turned off
- **GIVEN** the setting "EPUB without images" is on
- **WHEN** the same ebook is searched
- **THEN** `epub` is labelled "EPUB without images" and its descriptor points to that variant

### Requirement: Authors and language data
The generator SHALL convert author names from "Surname, Forename" to "Forename Surname", remove life dates, drop contributors named with a role in brackets (such as illustrators and translators) and keep at most three authors in catalogue order. The `language` SHALL be the BCP 47 code of the first listed language. Missing author data SHALL yield an empty `authors` list.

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
`getTextDownload(id, format)` SHALL resolve the ebook from the frozen index without any request and return one file descriptor with an HTTPS URL on the declared domains, `format`, no `sizeBytes`, no checksum and no `contentKey`, and a `User-Agent` header of the form `Golpo/<plugin version> (plugin org.golpo.gutenberg; +<contact>)` for the host's download of that file. An id that is not in the frozen index SHALL reject with `not-entitled` reason `not-found`. HTTP errors of the file download itself belong to the download manager; the plugin never fetches, prefetches or retries a file.

#### Scenario: EPUB descriptor
- **WHEN** the host requests `getTextDownload('345', 'epub')`
- **THEN** it receives one HTTPS file URL on `www.gutenberg.org`, `format: 'epub'`, no size, no checksum and no content key, and no request is made

#### Scenario: Unknown ebook
- **WHEN** the id no longer exists in the catalogue
- **THEN** the plugin rejects with `not-entitled` reason `not-found`

#### Scenario: Identifying client
- **WHEN** the host requests a download descriptor
- **THEN** the descriptor's headers carry a `User-Agent` of the form `Golpo/<plugin version> (plugin org.golpo.gutenberg; +<contact>)`

#### Scenario: Only declared endpoints
- **WHEN** the plugin's entry points are exercised for search and for every format
- **THEN** the plugin itself sends no request and every descriptor URL matches the documented file endpoints and nothing else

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

### Requirement: Offline tests and journey
The plugin's tests SHALL run without network access: the generator is tested on a small hand-written catalogue sample, and search and descriptors on the shipped index; no test downloads anything. The journey (search, choose audiobook, download, link, match, read) SHALL run against a recorded copy of the chosen file.

#### Scenario: Tests run offline
- **WHEN** the plugin tests run on a machine without network
- **THEN** all pass and none of them attempts a request

#### Scenario: Gutenberg journey
- **WHEN** the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab
- **THEN** the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1
