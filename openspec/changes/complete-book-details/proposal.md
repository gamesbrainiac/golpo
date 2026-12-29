# Proposal

## Why

Many books in a library lack a narrator, a series, a description, dates, an author or a cover. The owner asked on 2026-12-29 for a metadata plugin that fills them, first from Libro.fm. Libro.fm answers every automated request with 403 and no public API was found, so the owner chose "Use another source". All of these details are missing often.

A new source alone would change little: a metadata plugin can already return all of these fields, but the app keeps only a missing author and cover. It also reads narrator and series from the tags of a file and does not keep them.

## What Changes

- **Library**: a book keeps narrators, series and number, description, publisher, release date, language and ISBN, each with where it came from. A schema change.
- **Import**: narrator and series from the file's own tags are kept.
- **Enrichment**: a confident match fills every missing field, not only author and cover. The user's edits and the file's values are never replaced.
- **Books that are there already**: "Find missing details" for one book, a selection or the whole library.
- **Matching**: the ISBN goes to the plugin when it is known, and the length of the audio helps to choose the edition.
- **Screens**: the details of a book show the new fields and which source they came from; they can be edited.
- **Plugin**: `org.golpo.hardcover`, metadata only, on Hardcover's official API, signed in with the listener's own free account.

## Capabilities

### New Capabilities

- `book-details`: what the library keeps about a book, where it came from and how missing details are filled.

## Out of scope

- Libro.fm, by scraping or in any other way. If they offer a feed one day, it is a new plugin and nothing here changes.
- Audible data, also through Audnexus (owner's earlier decision against a real Audible plugin).
- Ratings, reviews, lists and reading progress from Hardcover.
- Sorting and grouping by series or narrator.
- Writing details into the audio files.
