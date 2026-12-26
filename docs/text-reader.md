# The text reader

Golpo shows a companion text (an EPUB, MOBI or TXT file) in the **Text** tab of the player, beside the
audio. This page is about what the reader accepts and what it makes of it: which parts of EPUB, MOBI and
TXT are understood, what is refused and why, what is thrown away without a word, the one internal text
model every format is converted to, the chapter cache, how links to the web are handled, and which checks
on a real device have not been made yet. It is written from the code as it is today, for someone who wants
to know what a given book will look like, or who wants to change a converter.

Other pages cover the neighbouring parts and are not repeated here:

- [companion-texts.md](companion-texts.md): linking a text to an audiobook (one text per audiobook, replace,
  unlink, backup), format detection, the archive guard, DRM detection, TXT decoding, free space, the player
  flows, and the security rules.
- [chapter-matching.md](chapter-matching.md): which text chapter goes with which audio chapter, following
  the audio, the estimated position, correction points and auto-scroll.
- [performance.md](performance.md) ("Companion text reader"): the performance tests and the device step.

The code is in `packages/golpo_core/lib/src/companion/` (pure Dart: the converters, the model and the cache,
run in a worker isolate) and `app/lib/features/player/text/` (the Flutter reader, which only draws the
model). There is no web view and no HTML engine at any point: a book is read by its own parser into the
model of this page, and the reader draws the model.

## From file to screen

1. **Link time.** The file is checked, copied to the library's storage and converted once, in a worker
   isolate, with progress and a wall-clock budget (60 seconds, `CompanionTextLimits.parseTimeout`). The
   converter writes the *chapter cache* (below) next to the stored original. Nothing is shown from the
   original after that.
2. **Open time.** The reader reads the cache manifest, then one chapter file at a time. Nothing is parsed
   when a book is opened, so a book of 5 MB opens as fast as a short one.
3. **Draw time.** The reader lays out the blocks of the chapters it holds (at most two) in a lazy sliver
   list, with the reader's own font, size, spacing and margins applied on top of the book's alignment,
   indent and spacing.

A cache that is missing, damaged or written by an older converter is rebuilt from the stored original with a
progress indicator (see "The chapter cache").

## EPUB

Both EPUB 2 and EPUB 3 are read, by one parser (`epub/`). The format is recognised from the bytes, not from
the file name; a file that is not an EPUB is read as what it is ([companion-texts.md](companion-texts.md),
"Supported formats").

### The package

- `META-INF/container.xml` names the package document. The package `version` ("2.0", "3.0", or empty) is
  recorded and does not change how the book is read.
- The **manifest** gives each item an id, a path (resolved against the package document, percent-decoded,
  never allowed to leave the archive: a remote, absolute or escaping address gives the item no path) and a
  media type.
- The **spine** gives the reading order. Only items that are `application/xhtml+xml` or `text/html` count; an
  item that is not in the manifest, is listed twice, has another media type or has no usable path is skipped
  with a warning. An `itemref` with `linear="no"` is not a chapter of its own and is not converted: a link to
  it becomes plain text. A spine with nothing readable in it is refused.
- A chapter's id is its manifest id with every character outside `A-Za-z0-9_-` replaced by `_`, cut to 56
  characters and made unique.
- **Metadata** kept: title, language, identifier, the `dc:creator` values (joined with ", "). The declared
  cover image is found but the reader does not show a cover from the text.
- **Fixed layout.** A package that declares `rendition:layout` as `pre-paginated` is not refused. Its content
  documents are converted like any others and shown as reflowable text, with the images in reading order.
  Positioning, page size and overlays are lost.

### Chapters and the contents list

The contents list of the reader is the book's own table of contents, taken from the first of these that
gives any entry:

1. the EPUB 3 **navigation document** (the manifest item with the `nav` property; its `nav` element of type
   `toc`);
2. the EPUB 2 **NCX** (the item the spine's `toc` attribute names, else any `application/x-dtbncx+xml`
   item);
3. the **spine**: one entry per linear document.

An entry that does not point at a spine document is dropped with a warning. A chapter's title is the first
contents entry that targets its document (a title for the document itself wins over one for a section in
it), else the first heading or title found in its first 16 KiB, else "Chapter N".

The contents decide chapter boundaries too (`epub/epub_chapter_split.dart`), when the book has a navigation
document or NCX:

- A document that several contents entries target at fragments inside it (several stories in one file) is cut
  before each targeted top-level block, one chapter per entry. What comes before the first target stays a
  chapter of its own only if it has a heading; otherwise it opens the first piece.
- A document that no entry targets and that has no heading, right after a document that was cut (a body
  split over files by size, as Project Gutenberg does), joins the chapter before it.

Links and note references that pointed into a cut or joined document are moved to the chapter that now holds
their anchor. The list is kept to 5,000 entries and 8 levels of nesting; the reader shows chapters, not the
nesting (the hierarchy is flat).

### XHTML elements

A content document is parsed as XML (strictly when it is well formed, otherwise by a bounded tolerant mode
that repairs a limited number of errors) and converted by an **allowlist** (`epub/xhtml_converter.dart`): only
the elements below build anything, so nothing outside them can reach the model.

| Becomes | Elements |
| --- | --- |
| Heading (levels 1 to 6) | `h1` to `h6` |
| Paragraph | `p`, and loose text and inline content in any container |
| Block quote (blocks nest to `maxBlockNesting`, 16) | `blockquote` |
| List, ordered or not, with the `start` of an ordered one; content outside an `li` becomes an item of its own | `ul`, `ol`, `menu`, `dir`, `li` |
| Definition list: each `dt` is a strong paragraph, each `dd` is read as a container | `dl`, `dt`, `dd` |
| Preformatted text, spaces and line breaks kept | `pre`, `listing`, `xmp`, `plaintext` |
| Horizontal rule | `hr` |
| Table: rows of cells (see below) | `table`, `thead`, `tbody`, `tfoot`, `tr`, `td`, `th`, `caption` |
| Image | `img`, and the `image` elements of an `svg` that name an image of the book |
| Line break | `br` |
| Emphasis | `em`, `i`, `cite`, `dfn`, `var` |
| Strong | `strong`, `b` |
| Subscript, superscript | `sub`, `sup` |
| Link, or note reference | `a` with an `href` |
| Ruby: the base text, with the annotation in parentheses | `ruby`, `rt` |
| Only their fallback content | `epub:switch` (its `default`) |
| Containers: unwrapped, their content kept in order, with their margins and alignment | `html`, `body`, `div`, `section`, `article`, `aside`, `nav`, `header`, `footer`, `main`, `figure`, `figcaption`, `address`, `center`, `details`, `summary`, `hgroup`, `search` |
| MathML: only its `alttext`, as text | `math` |

Every other element is *unknown*: it produces no block of its own and its text is kept as plain text. That
covers `span`, `u`, `s`, `small`, `big`, `mark`, `q`, `code`, `kbd`, `abbr`, `font` and the like (they are
not styled; the reader has no inline styles besides the four above).

**Tables.** A table becomes rows of cells. A cell holds inline content only: the block content of a cell is
flattened to lines (a `LineBreakSpan` between them), nested tables become their text, images in a cell are
left out, and `rowspan` and `colspan` are ignored. A table is cut at 10,000 rows and 100 cells to a row.

**Anchors.** The `id` of any element is kept as an anchor on the block that follows it (up to 64 per block),
in an injective ASCII form: letters, digits, `_`, `.` and `-` are kept, any other character becomes `:` plus
its code point in hexadecimal and `.`, and an id that would be longer than 128 characters is cut and ends in
a hash.

**Attributes read.** Only `id`, `href`, `src`, `alt`, `start`, `alttext`, `class`, `role` and `epub:type`,
and, for the CSS subset, `style`, `type`, `media` and `rel`. Plus, for MOBI 6 markup (below), `align`,
`width` and `height` on the old tags that use them.

### CSS properties

The styling is a **subset** (`epub/css_subset.dart`): inline `style` attributes, `<style>` elements and linked
local style sheets of the book. A style sheet is read only if it is a manifest item of the book; nothing is
fetched. What comes out of the cascade is only typed flags and step counts, never a CSS string, number or
URL, so the model cannot carry one.

| Property | What is honoured |
| --- | --- |
| `font-style` | `italic` and `oblique` (any value starting with it) make the text emphasised; `normal` cancels |
| `font-weight` | `bold`, `bolder` and numbers from 600 make it strong; `normal`, `lighter` and lower numbers cancel |
| `text-align` | `left`/`start`, `right`/`end`, `center`, `justify` become the block's alignment (start, end, centre, justify) |
| `text-indent` | the first-line indent of a block, in steps of 16 px, up to 8 steps; inherited |
| `margin`, `margin-top`, `-right`, `-bottom`, `-left` | the side margins (steps of 16 px, up to 8) and the space before and after a block (steps of 8 px, up to 4); `auto` counts as 0; not inherited |
| `vertical-align` | `sub` and `super` |
| `display` | `none` omits the element and everything in it |
| `visibility` | `hidden` and `collapse` omit the element's own text (a descendant may be visible again); inherited |

`!important` is honoured. A value must be a plain keyword or a number with a unit; one with a URL, string,
`calc()`, `var()`, `expression()` or escape is dropped as the sheet is parsed. Lengths are read in `px`, `pt`,
`pc`, `em`, `rem`, `ex`, `ch`, `%`, `in`, `cm`, `mm` and `q`: one `em` is 16 px, a percentage is taken of 600
px, and a length is rounded to the nearest step and clamped. A length without a unit is only accepted when
it is 0. Negative lengths count as 0 steps.

Selectors: type, class, id, `*`, compounds of those, and the descendant and child combinators, in comma
lists. A rule with any other selector (attributes, pseudo-classes, pseudo-elements, sibling combinators,
namespaces) is ignored whole. `@media` applies when its query is empty, `all` or `screen` (or `only` of
those); local `@import`s are followed (to depth 3, at most 8 per sheet); `@font-face`, `@page`,
`@namespace`, `@charset`, `@keyframes`, `@supports` and unknown at-rules are skipped.

The old presentational markup of MOBI 6 is read the same way, below the style sheets in priority: `<center>`
and `align="..."` for alignment, and `<p width>` and `<p height>` for first-line indent and space before.

### Images

- A manifest image of type `image/jpeg`, `image/png`, `image/gif` or `image/webp` can be shown. SVG images,
  and any other type, are dropped (with a warning). Remote (`http:`, `https:`, any scheme, `//host`) and
  `data:` images are dropped and never fetched.
- At link time each image is read with a size bound, its real format is taken from its bytes (a mismatch
  with the declared type refuses the image), its dimensions are read from the header *before* any pixel
  buffer exists, only the first frame is decoded, the EXIF orientation is applied and all metadata is
  stripped. The longest edge is scaled down to 1,600 px (a smaller image is never enlarged). JPEG stays JPEG
  at quality 85; PNG, GIF and WebP are stored as PNG. They are written to `img/<name>` in the text's cache.
- An image that is refused, too large or cannot be decoded does not fail the book: its block is replaced by
  its alternative text (or dropped when there is none), and the link result carries a warning.
- In the reader an image is drawn from its cache file (`Image.file`, so never from the network), scaled to
  the column and at most 1.6 column widths tall. Its alternative text (up to 1,000 characters) is its screen
  reader label; with none, the label is "Illustration" ("Illustration 2 of 5" when the chapter has several).
  If the file cannot be read, the alternative text (or "Illustration") is shown instead.

### Footnotes and internal links

- An internal link names a chapter and, usually, an anchor. A link to the document it is in, to a linear
  spine document of the book or to a `#fragment` is kept; a link to anything else in the archive (a
  non-linear document, an image, a style sheet) becomes plain text. After conversion every internal link is
  resolved against the real chapters and anchors: one whose chapter or anchor is missing becomes plain text,
  and the number of such links is reported with the link result.
- A link inside a link is flattened (the outer one wins).
- A **note reference** is an internal link that points at an anchor and is marked as one: `epub:type`
  containing `noteref`, `role="doc-noteref"`, a class named `fnanchor`, `noteref`, `footnote-ref`, `footnoteref`,
  `fn-ref` or `fnref`, or a marker of at most 8 characters inside a superscript. It is drawn as a small
  underlined marker.
- Tapping an internal link or a note reference **jumps** to the target block and pushes the place it left on
  the *Back* stack (20 places deep; the oldest is dropped). A link whose anchor is missing does nothing.
  `TextAnchorIndex.noteBody` in the model can produce the first blocks of a note for showing in place, but
  the reader does not use it: notes are followed as jumps today.
- A jump by hand takes the Text tab out of "following the audio" ([chapter-matching.md](chapter-matching.md)).

### Links to the web

See "Links to the web" below; it is the same for every format.

## MOBI and KF8

Read by an own parser (`mobi/`), at link time, from the file with random access (never whole in memory).

- **Container.** PalmDB and MOBI headers, PalmDOC compression, HUFF/CDIC compression, uncompressed text,
  EXTH metadata (title, authors, language), image records, the INDX/NCX table of contents. The text encoding
  must be Windows-1252 or UTF-8 and the compression one of the three above; anything else is refused at link
  time with "This MOBI file uses an unsupported format". A bare PalmDOC book (`TEXtREAd`) whose text has no
  markup is read as plain text (the TXT converter).
- **MOBI 6** (HTML 3.2-like, not XML): a tolerant tokenizer builds the same document tree an EPUB content
  document gives, so the **same allowlist** decides what is kept. MOBI-only markup is rewritten first:
  `<a filepos=N>` links to the anchor at byte offset N, `<a name>` is an anchor, `<img recindex=N>` is image
  N of the book, `<mbp:pagebreak/>` ends a unit and is a chapter boundary candidate, `<font>`, `<u>`, `<big>`
  and `<small>` keep their text only. A `filepos` that lands inside a block is moved to the block that
  holds it.
- **KF8** (the newer format, also in the "combined" files that hold both): the flows, skeleton and fragment
  tables are read and the original XHTML parts are reassembled and passed through the EPUB converter, with
  the same CSS subset (a `kindle:flow` style sheet is a local sheet). `kindle:pos` links become anchors,
  `kindle:embed` becomes an image of the book, any other `kindle:` reference is removed and its link is plain
  text. In a combined file the KF8 part is converted when it converts without a failed part; otherwise the
  MOBI 6 part, with a warning that says why.
- **Chapters**, in this order, the first that gives any: the NCX index (every entry at every depth, flattened;
  entries at one offset share a chapter, titled "Parent: Child"); the guide's contents page; page breaks
  (KF8: part boundaries) plus headings; the TXT heading heuristics; one chapter. Whatever precedes the first
  entry is a chapter titled "Front matter". A chapter beyond 1,000,000 characters, 50,000 blocks or 250,000
  nodes is split into parts titled "(2)", "(3)".
- **DRM.** A file whose PalmDOC header has a non-zero encryption type is refused as protected.
- **Images** go through the same image stage as EPUB.

## TXT

A text file is decoded by the rules in [companion-texts.md](companion-texts.md) ("TXT") and converted by
`txt/txt_convert.dart`:

- Line endings and control characters are normalised. The Project Gutenberg start and end markers bound the
  body when they are there.
- Paragraphs are split on blank lines. When at least 80 percent of the wrapped lines end within 5 columns of
  the same width (and there are at least 3 of them) the text is taken as hard wrapped and the lines are
  re-flowed. A paragraph over 10,000 characters or 1,000 rows is split at a space.
- Chapter headings are found by a score (a keyword such as "Chapter", "Book", "Part" or "Volume" with an ordinal in
  digits, words or Roman numerals; a bare "Prologue" or "Epilogue"; a numbered title such as "IV. The Storm"; a short all-capital line isolated by blank lines; a
  contents list is recognised and not taken for chapters; a part or book heading directly above a chapter heading is merged into its title). A line must be at most 80 characters and score at
  least 6; two headings need at least 20 words of text between them; fewer than two headings gives **one
  chapter**, titled with the book title (or "Text"). A chapter over 1,000,000 characters or 50,000 blocks
  is split into sections.
- Only paragraphs and headings are produced (a chapter's title is a level 1 heading; a sub heading inside the
  chapter is level 2): there are no images, links, emphasis or styles.

## What is refused, and why

A refusal happens at link time, before anything is stored, and shows one of these messages. The numbers are
named constants in `ingest/limits.dart` (`CompanionTextLimits`); the table gives the constant of each.

### Refused outright

| What | Why | Message |
| --- | --- | --- |
| A file over 100 MiB (104,857,600 bytes; `maxFileBytes`; exactly that size is accepted) | memory and time are bounded by the file size | "This file is too large to link (limit 104.9 MB)" |
| A format that is not EPUB, MOBI or readable text | the reader has no other converter | "Golpo can link EPUB, MOBI and TXT files" |
| **Encrypted books**: an EPUB whose `encryption.xml` declares anything but font obfuscation, or a MOBI with a non-zero encryption type | the text cannot be read without a key, and Golpo never handles keys or removes DRM | "This book is protected by DRM and cannot be used in Golpo" |
| An EPUB archive with a hostile or oversize entry: an absolute or `..` path, a symbolic link, a nested archive, colliding or overlapping entries, more than 10,000 entries (`maxArchiveEntries`), an entry over 50 MiB (`maxArchiveEntryBytes`), more than 400 MiB expanded (`maxArchiveExpansionBytes`), a ratio over 200:1 (`maxCompressionRatio`) | a zip bomb or path traversal must not touch the disk or memory | "This file looks unsafe" |
| A damaged, cut-off, split, zip64 or password-protected archive, a book with no readable chapter, a spine of nothing readable | nothing to show | "This book could not be read" |
| An EPUB spine of more than 5,000 items (`maxEpubSpineItems`), a package document over 4 MiB (`maxEpubXmlBytes`) or with more than 20,000 manifest items (`maxEpubManifestItems`), 200,000 elements (`maxEpubXmlElements`) or nested deeper than 128 (`maxEpubXmlDepth`) | the package document is read whole | "This file looks unsafe" |
| An XML document with a DOCTYPE that has an internal subset | the only place an entity can be defined | "This book could not be read" |
| A MOBI with another compression or encoding than listed above, or whose structure does not add up | cannot be decoded | "This MOBI file uses an unsupported format" or "This book could not be read" |
| A text file that is binary, or decodes with more than 1 percent replacement characters (`maxReplacementPercent`) | it would show garbage | "This file does not look like readable text" |
| More than the free space the link needs (the file, plus the estimated cache, plus 16 MiB: `spaceMarginBytes`) | a full device must not be left full | "There is not enough space: ..." |
| A conversion that takes longer than 60 seconds (`parseTimeout`) | a hostile file must not hold the worker | the ingest fails; nothing is stored |

**Scripts and remote resources are not a reason to refuse a book**; they are *dropped* (below), the rest of
the book is kept, and the reader never runs or fetches either.

### Cut short, with a warning (the book is kept)

| What | Limit (constant) | What happens |
| --- | --- | --- |
| A content document | 8 MiB (`maxXhtmlDocumentBytes`), nesting 256 (`maxXhtmlDepth`), 250,000 elements (`maxXhtmlElements`) | that chapter is empty; the other chapters are kept |
| Tolerant parse of a malformed document | 100 repairs (`maxXmlRecoveryErrors`), documents up to 2 MiB (`maxXmlRecoveryChars`) | a document that needs more fails its chapter |
| Text in one chapter | 4,000,000 characters (`maxXhtmlChapterChars`) | the rest of the chapter is cut |
| Blocks, spans and cells in one chapter | 100,000 top-level blocks (`maxBlocksPerChapter`), 1,000,000 nodes (`maxNodesPerChapter`) | the rest of the chapter is cut |
| Chapters in a text | 5,000 (`maxTextChapters`) | a TXT or MOBI is cut at 5,000 (an EPUB is refused by its spine limit) |
| One block | 1,000 spans (`maxSpansPerBlock`), 100 links (`maxLinksPerBlock`), 20,000 characters (`maxCharsPerBlock`), 1,000 characters without a line-break opportunity (`maxUnbrokenRunChars`) | the block is split into consecutive blocks of its kind |
| Span and link nesting | 16 in the converter (`maxXhtmlSpanNesting`), 32 in the cache (`maxSpanNesting`); blocks nested 16 deep (`maxBlockNesting`) | deeper markup keeps its text without more wrappers |
| An image | 40 megapixels (`maxImageMegapixels`), 32,768 px on a side (`maxImageDimension`), 20 MiB (`maxImageFileBytes`), a longest stored edge of 1,600 px (`maxImageEdge`) | refused images are replaced by their alternative text; larger-than-edge ones are scaled |
| Images in a text | 1,000 (`maxImagesPerText`), 150 MiB stored (`maxImageTotalBytes`) | later images are omitted |
| A style sheet | 1 MiB each (`maxStylesheetBytes`), 4 MiB per book (`maxCssBytesPerBook`), 20,000 rules (`maxCssRulesPerBook`), 64 declarations per rule (`maxCssDeclarationsPerRule`), 32 selectors per rule (`maxCssSelectorsPerRule`), 8 parts per selector (`maxCssSelectorParts`), 16 style sources per document (`maxCssSourcesPerDocument`), a `style` attribute of 4,096 characters (`maxStyleAttributeChars`) | the sheet or rule is ignored |
| Selector work in one chapter | 20,000,000 match steps (`maxCssMatchSteps`) | the chapter is converted with no styles |
| An external address | 2,048 characters (`maxExternalUrlChars`) | the link becomes plain text |
| Contents | 5,000 entries (`maxEpubContentsEntries`), 8 levels (`maxEpubContentsDepth`), titles of 200 characters (`maxEpubTitleChars`) | the rest is dropped or cut |
| MOBI text | 64 MiB decompressed (`maxMobiTextBytes`), 16 Mi tokens (`maxMobiTokens`), 5,000 images (`maxMobiImageReferences`), 5,000 contents entries (`maxMobiTocEntries`), 100,000 link targets (`maxMobiLinkTargets`) | the book is converted up to the limit and marked cut short; links past the table stay plain text |
| MOBI structure | 10,000 KF8 parts (`maxKf8Parts`), 65,536 fragments (`maxKf8Fragments`), 1,024 flows (`maxKf8Flows`), a HUFF dictionary of 256 records (`maxMobiHuffRecords`) | a book that exceeds them is refused |

Cache files have their own bounds, applied when they are read as well as written: 16 MiB per manifest or
chapter file (`maxChapterFileBytes`), strings of 1,000,000 characters (`maxTextStringChars`), 64 anchors on a
block (`maxAnchorsPerBlock`), 100,000 spans in a list (`maxSpansPerList`), tables of 10,000 rows
(`maxTableRows`) and 100 columns (`maxTableColumns`). A chapter file that breaks one is treated as corrupt
and rebuilt.

### Time limits

| Limit | Value | Where |
| --- | --- | --- |
| Whole conversion at link time or on rebuild | 60 seconds | `CompanionTextLimits.parseTimeout` |
| The reader waiting for an open or rebuild with no answer and no progress | 90 seconds, restarted by every progress report; then the failure state with Retry | `readerOpenStallLimit` (`reader/reader_limits.dart`) |
| First screen of a 5 MB, 120-chapter book already linked | under 1 second (budget of the performance test) | [performance.md](performance.md) |
| Frames of a 100,000-word chapter on the host | median under 16.7 ms, 90th percentile under 50 ms, none over 250 ms (on the host's debug build, a regression guard: not a device result) | `app/integration_test/text_reader_perf_test.dart` |

## What is silently ignored

The reader does not warn about these and the book is otherwise shown whole:

- **Scripts and every kind of active content**: `script`, `noscript`, event attributes (`onclick` and the
  rest, never read), `iframe`, `frame`, `object`, `embed`, `applet`, `canvas`, forms and form controls,
  `audio`, `video`, `source`, `track`, `map` and `area`, `dialog`, `template`, `portal`. They give no block
  and no text.
- **Remote resources**: images with a remote address or a `data:` URL, remote style sheets, remote
  `@import`s, remote `kindle:` resources, web fonts. Nothing is requested.
- **Fonts**: embedded fonts are skipped when the archive is extracted and never used; the reader draws with
  its own typeface (serif or sans, by the user's choice).
- **Style**: every CSS property beyond the table above (colours, fonts, sizes, floats, positioning, borders,
  backgrounds, `line-height`, `text-transform`, `list-style` and so on), every selector beyond the subset,
  inline styles other than emphasis, strong, sub and superscript, `rowspan` and `colspan`.
- **Head content**: `head`, `title`, `meta`, `base`, `link` (apart from its use as a local style sheet),
  `style` (apart from its use by the CSS stage), `rp`.
- **Links** with a scheme other than `http` or `https` (`javascript:`, `file:`, `mailto:`, `tel:`, custom
  schemes), with a user name or password, with an unreadable host, or longer than 2,048 characters: kept as
  plain text. Links to a missing or non-chapter target: plain text.
- **SVG** other than the `image` elements that name an image of the book; MathML other than its `alttext`.
- **Hidden content** (`display: none`; `visibility: hidden` text).
- **Spine items that are not text** (images, SVG pages, scripted pages), non-linear documents, and contents
  entries that point outside the spine.
- Whatever a MOBI carries that the model cannot hold: fonts, audio, video, scripts.

## The internal text model

Every converter produces the same immutable value, `TextDocument` (`model/text_model.dart`), and nothing
else reads a book. The reader, the chapter matcher and the position logic work on it only.

- A **document** has a converter version, a title, a language and a list of **chapters**. A chapter has a
  stable id (`A-Za-z0-9_-`, unique in the text), a title and a list of top-level **blocks**.
- A **block** is one of:

  | Block | Holds |
  | --- | --- |
  | `ParagraphBlock` | inline spans |
  | `HeadingBlock` | a level (1 to 6) and inline spans |
  | `BlockQuoteBlock` | blocks |
  | `ListBlock` | ordered or not, the first number, and items that each hold blocks |
  | `PreformattedBlock` | text, whitespace kept |
  | `HorizontalRuleBlock` | nothing |
  | `TextImageBlock` | a path `img/<name>`, the alternative text and, when known, the width and height |
  | `TableBlock` | rows of cells, each cell inline spans and a header flag |

  Every block can have anchor ids (so a link can name it) and a **layout** of three things in steps, never
  in lengths: an alignment (start, end, centre, justify), a first-line indent and side margins (steps of 16
  logical pixels at 100 percent text size, up to 8) and space before and after (steps of 8, up to 4).
- **Inline spans**: text (`TextRun`), a line break, a styled span (emphasis, strong, superscript,
  subscript) with children, a link (`LinkSpan`) with a target and children, and a note reference
  (`NoteReferenceSpan`) with an internal target and children.
- A **link target** is either *internal* (a chapter id and an optional anchor id) or *external* (the address,
  kept as text only; the reader never loads it).
- A **position** in a text is a `TextLocation`: chapter index, top-level block index and character offset
  into the block's plain text. Never a pixel offset, so it survives a change of font size, spacing or margin,
  and a rebuild of the cache with a newer converter (it is clamped to the new chapter list).

Nothing else is expressible: there is no colour, font family, size, URL of a resource, script, form or frame
in the model, so a converter that wanted to carry one could not.

The model is *normalised* before it is cached (`model/block_normaliser.dart`), whichever converter made it:
a block over the per-block limits is split into consecutive blocks of its kind, never truncated, so no
block can be too expensive to lay out.

## The chapter cache

For a text with id `<id>` the folder `Texts/<id>/` under the library's storage root holds `original.<ext>`
(the file as it was added) and `chapters/`:

| File | Holds |
| --- | --- |
| `manifest.json` | the cache layout version (`textCacheFormat`, 2), the converter version, title, language and, for each chapter, its id, title and block count |
| `<n>.json` | chapter `n` (counting from 0): its id, title and blocks, as stable JSON in a fixed key order |
| `img/<name>` | an image, as stored by the image stage; only names of the form `img/` plus one plain file name are ever opened |
| `words.json` | the word-offset index the estimated position uses ([chapter-matching.md](chapter-matching.md)); built at link time and rebuilt on its own when missing |

Chapter files are written first and the manifest last, each by writing a temporary file and renaming it, so
a folder that has a manifest holds a complete cache. File names come from numbers, never from text.

**Reading** takes one file per chapter. The reader holds **at most two chapters** in memory
(`readerResidentChapters`): the current one and a neighbour, which is loaded when the top or bottom visible
block is within 10 blocks of its edge (`readerPreloadBlocks`). The list is lazy, so the built paragraphs stay
a few dozen however long the chapter is.

**Rebuilding.** The cache is rebuilt from the stored original, in the worker isolate, with progress (a
progress indicator in the reader), at most once at a time per text (a second reader joins the running
rebuild), when:

- the manifest or a chapter file is missing or does not decode;
- a chapter file disagrees with the manifest (another id, another block count);
- a chapter holds a block over the per-block limits (a cache written before they existed, or tampered with);
- the cache layout or the converter version differs from the current one. The converter versions today are
  EPUB 5, MOBI 5 and TXT 2 (`epubConverterVersion`, `mobiConverterVersion`, `txtConverterVersion`); each is
  raised whenever the converter's output for the same book changes.

When the original is gone as well (a restored backup holds the row, not the file), the reader shows the
"file missing" state. The saved reading position survives a rebuild: it is fitted to the new chapter list.
Appearance never changes the cache.

## Links to the web

A link to a web address is the one thing in a book that reaches outside the app, and it is handled in three
steps, none of which loads anything:

1. **At conversion** only `http` and `https` addresses are kept, as external links; an address with a user
   name or password, an empty host, a control, space or bidirectional-override character, or more than 2,048
   characters is kept as plain text. Every other scheme is dropped the same way.
2. **On tap** the reader does not open anything. It shows the sheet "Open this link?" with the **full
   address** as selectable text and the host on its own line, in its ASCII (punycode) form. A host the
   book wrote with other characters, or with a `xn--` label, is flagged, and a host that mixes Latin,
   Cyrillic and Greek letters gets a look-alike warning. The sheet and the launcher use the same single
   decision (`resolveExternalLink`), so the host the user reads is the host that is contacted. Anything that
   decision cannot vouch for (look-alike slashes, dots or at-signs, invisible characters, a host that fails
   IDNA, IPv6 literals, odd IPv4 notations, a trailing dot, percent-escaped ASCII, decomposed accents) is
   ignored without a message.
3. **Only "Open"** passes the address to `url_launcher`, as an external application: the system browser,
   never a web view in the app. If nothing can open it the reader says "Could not open the link".

The reader makes no network request of its own while a book is read.

## What has not been checked on a device

Everything on this page is checked by tests that run on the development machine: the converters on
generated and hostile books, the reader in widget tests, and the host performance tests. None of it has been
checked on a real phone or tablet yet. Specifically still to do:

- The **large-book device step** in [performance.md](performance.md) ("Device step (owner-run)"): the first
  screen of a 5 MB book within 1 second, no janky frames scrolling a long chapter, the two-chapter memory
  cap, on the reference tablet. The host numbers (the first screen in about 60 to 80 ms, the frame median
  about 3 ms) are on a fast desktop in debug mode and do not predict the tablet.
- The **device checklist** of the companion-texts change (rotation, a large book, a screen reader on
  TalkBack and VoiceOver, offline reading, background audio while reading), and the end-to-end journey on
  an emulator and a simulator.
- The **nightly fuzz job** for the EPUB, MOBI and TXT parsers is not set up; the parsers are covered by the
  hostile-corpus and limit tests only.
- **Real-world books.** The converters are tested on generated books and a few public domain samples; EPUBs
  and MOBIs produced by other tools (many Kindle conversions, publisher EPUBs with unusual structure) may
  show gaps this page does not predict. Fixed-layout and comic-style books are read as text only, by
  design.

## Tests

- The scenarios are in `features/text-reader/`; run them with `make bdd`. The two large-book scenarios are
  `@owner-run` (see their feature file for how to run them on the host).
- Unit tests of the converters, the model and the cache: `packages/golpo_core/test/companion/`. The reader:
  `app/test/features/player/text/`. The security tests are tagged `security`.
