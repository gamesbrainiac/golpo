# Companion text fixtures

Small placeholder files for the `companion-texts` features (`features/companion-texts/`)
and the tests of the `add-companion-texts` tasks. All text in them was written for Golpo
and is not taken from any book. Tasks 1.3 to 1.11 fill them in or add the hostile
corpus (zip slip, zip bomb, recursive entities, DRM EPUB and MOBI, truncated archive)
next to them; nothing here is downloaded.

| File | What it is | Used by |
| --- | --- | --- |
| `sample-book.epub` | Valid EPUB 3 with two short chapters and a navigation document; `mimetype` is the first, stored entry | link, sniffing (also renamed to `book.txt`), validation |
| `dracula-shortened.epub` | Written by `make-dracula-shortened.mjs` next to it: the structure and the 27 chapter headings of "Dracula" (typed in from the novel's contents, public domain) with made-up text. Not a recording of Project Gutenberg's file; nothing was downloaded. `make test-tools-e2e` checks that the script still writes exactly this file | the companion text journey (`docs/device-tests.md`) |
| `utf8-bom.txt` | UTF-8 with a byte-order mark and the word "café" | TXT decoding (TXT-105) |
| `windows-1252.txt` | Windows-1252 bytes with curly quotes (0x93, 0x94) | TXT decoding (TXT-105) |
| `binary-named.txt` | 49 bytes of binary data with many invalid UTF-8 sequences, named `.txt` | TXT rejection (TXT-105), sniffing (TXT-103) |
| `text-search-results.json` | What a `texts` plugin answers for "Dracula Bram Stoker": two results with formats and sizes (titles and ids only, no text) | Link a text, format filter (TXT-116), text download (TXT-118) |

Fixtures for steps that name a MOBI, an oversize file (150 MB), a DRM EPUB or MOBI and
the other hostile archives are generated in memory by the step definitions of the
implementing tasks; they are not stored here.
