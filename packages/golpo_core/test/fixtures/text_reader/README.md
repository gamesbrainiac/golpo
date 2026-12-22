# Text reader fixtures

Sample EPUB, MOBI and TXT files for the `text-reader` features
(`features/text-reader/`) and the tasks 2.2 to 2.24 of `add-companion-texts`. All text
was written for Golpo; nothing is taken from a book and nothing is DRM-protected. Each
file is a few kilobytes.

The binary files are built by code in `test/support/text_reader_fixtures.dart` (no
binary is committed); the TXT files are committed here.

| Fixture | What it contains |
| --- | --- |
| `sampleEpub3()` | EPUB 3, "Harbour Lights": 3 chapters, navigation document, headings, italics, an inline PNG with alt text "A lighthouse", a footnote reference to a note in chapter 3 |
| `sampleEpub2()` | EPUB 2, "Old Style": 2 chapters, NCX table of contents, no navigation document |
| `epubWithNavEntries(n)` | EPUB 3 with an n-entry navigation document (24 for the spec scenario) |
| `fixedLayoutEpub()` | EPUB 3 declaring `rendition:layout` pre-paginated, two absolutely positioned pages with an image |
| `floatingStylesEpub()` | EPUB 3 whose style sheet uses `float` and `position: absolute` |
| `scriptedEpub()` | EPUB 3 chapter with a script element, an `onclick` handler, a remote image and an external link |
| `sampleMobi()` | Non-DRM MOBI 6, uncompressed, two chapters separated by a page break, no INDX table of contents; `compression: unsupportedMobiCompression` gives the undecodable case |
| `buildMobi()` (`test/support/mobi_fixtures.dart`) | Generated MOBI 6 for the container reader (task 2.7): no, PalmDOC or HUFF/CDIC compression, UTF-8 or Windows-1252, trailing entries, EXTH metadata, PNG/JPEG/GIF image records, INDX/FLIS/FCIS/EOF records, a KF8 part after a boundary or KF8 only; `palmDocBook()` is a bare `TEXtREAd` book |
| `chapterHeadingsTxt()` | TXT with 27 chapters headed "CHAPTER I." to "CHAPTER XXVII.", wrapped at 72 columns |
| `hardWrappedTxt()` | TXT of two paragraphs wrapped at 72 columns |
| `noHeadingsTxt()` | TXT of three loose paragraphs, no headings |
| `harbour-lights.txt` | Committed TXT: a Gutenberg-style START and END marker around two chapters |
| `no-headings.txt` | Committed TXT: loose paragraphs, no headings |
| `toc-and-headers.txt` | Committed TXT: a table of contents, four chapters, a repeated running header "THE HARBOUR TIMES", stray page numbers, a prose line starting "Chapter one" and an "EPILOGUE" |
| `golden/*.chapters.json` | Golden chapter lists of the TXT converter (`test/companion/txt_convert_test.dart`); rewrite with `GOLDEN_UPDATE=1` |
| `buildNcxIndex()`, `withFilepos()` (`test/support/mobi_fixtures.dart`) | NCX index records (INDX with TAGX, IDXT, CNCX labels) for `buildMobi(indxRecords:)`, and `filepos` placeholders filled with real byte offsets (task 2.8) |
| `golden/mobi-*.chapters.json` | Golden chapter lists of the MOBI 6 converter, one per table of contents source (`test/companion/mobi_convert_test.dart`); rewrite with `GOLDEN_UPDATE=1` |
