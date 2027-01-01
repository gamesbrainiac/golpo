# Companion texts

An audiobook can have a companion text: an EPUB, MOBI or TXT file that the Text tab of the player
shows beside the audio. Golpo is not an ebook reader: a text exists only to be read along with its
audiobook, so there is no screen that opens a text that is not linked to a book. This page is for
a contributor. It describes the linking model, the formats and what each converter keeps, the
limits, the user flows and the security rules. The requirements are in
`openspec/changes/add-companion-texts/specs/companion-texts/spec.md` (and the `text-reader` and
`plugin-gutenberg` specs next to it); the behaviour is checked by the scenarios in
`features/companion-texts/` and `features/text-reader/`. The design decisions are in
`openspec/changes/add-companion-texts/design.md`; where the code differs from the design, this page
describes the code (see "Where the code differs from the design" at the end).

Other pages cover neighbouring parts and are not repeated here:
[text-reader.md](text-reader.md) (what each format's converter understands, drops and refuses,
the internal text model, the chapter cache and links to the web),
[chapter-matching.md](chapter-matching.md) (which text chapter goes with which audio chapter,
following the audio, the estimated position, correction points and auto-scroll),
[search.md](search.md) (the text sections of unified search),
[acquisition.md](acquisition.md) (how a download reaches the library) and
[flavours.md](flavours.md) (what a backup carries).

All parsing, validation, conversion and matching is pure Dart in
`packages/golpo_core/lib/src/companion/` and runs in an isolate; the Flutter code in
`app/lib/features/companion_text/` and `app/lib/features/player/text/` only renders the result and
reports gestures.

| Folder (under `packages/golpo_core/lib/src/companion/`) | What it holds |
| --- | --- |
| `link/` | `CompanionTextService` (link, replace, unlink, unlinked texts), the opener, the backup section, preserved data |
| `ingest/` | format sniffing, limits, archive guard, DRM check, TXT decoding, the ingest pipeline, the free-space estimate, the converter registry |
| `epub/`, `mobi/`, `txt/` | the three converters |
| `model/` | the internal text model and the per-chapter cache |
| `matching/`, `position/` | chapter matching, follow mode, estimated position (see [chapter-matching.md](chapter-matching.md)) |
| `appearance/` | the reader's font, spacing and margin settings |

## The linking model

### What is stored where

- **The file.** Each text has a folder `Texts/<text id>/` under the library's storage root
  (`TextIngestLayout`, `ingest/ingest_pipeline.dart`). `<text id>` is a UUID. The folder holds
  `original.<ext>` (a byte-for-byte copy of the file that was added; the user's own file is only
  read) and `chapters/`, the converted cache: `manifest.json`, one `<n>.json` per chapter, `img/`
  for the images that were kept and `words.json` (the word-offset index of the estimated position).
- **The link.** One row of the Drift table `companion_texts` per text: id, `book_id`, format, title,
  authors, language, source kind, plugin id and item id, size, SHA-256 of the original, converter
  version, the whole-book estimate flag and the import time (`library/db/tables.dart`;
  `CompanionTextLink` in `link/link_types.dart`). `book_id` is nullable and **unique**.
- **What belongs to the pair (audiobook, text).** Chapter matches (`text_chapter_matches`), the
  reading position (`text_reading_positions`) and correction points (`text_correction_points`) are
  keyed by audiobook and deleted with it by a foreign key cascade. See below for what keeps them.

### One text per audiobook, and one audiobook per text

`book_id` is unique, so the schema itself allows one text per audiobook, and a text row has one
`book_id`, so a text is linked to at most one audiobook. The same book file for two audiobooks is
two texts (two folders, two rows). A row with no `book_id` is an **unlinked text**: a file on the
device that no audiobook uses. Linking never changes the audiobook's items, chapters or progress.

A second link to a book that has one needs `replace: true`, which the app passes only after the
user confirmed ("Replace the text?"). The new file is copied, validated and converted first; the old
link is changed only in the final database transaction, so a failure or a cancel leaves it and its
files untouched. The replaced text becomes an unlinked text, and what was remembered for the book
(matches, reading position, corrections) is discarded.

### Unlink, delete and relink

| Action | Link row | File and cache | Matches, position, corrections |
| --- | --- | --- | --- |
| Unlink, **Keep file** | `book_id` set to null (an unlinked text) | kept | kept, marked as belonging to this text (settings key `companion.preserved.<book id>` = text id), hidden while unlinked |
| Unlink, **Delete file** | removed | removed (also what other books had kept for this text) | removed |
| Link the kept text to the **same** book again | `book_id` set | unchanged | restored, manual match rows and correction points included (`CompanionLinked.restored`); the whole-book flag too |
| Link the kept text to **another** book | `book_id` set | unchanged | the other book starts fresh and the whole-book flag is reset (task 1.30); the first book's preserved rows stay, hidden, and come back only if this text is linked to that first book again |
| **Replace** (another text takes the link) | old text becomes unlinked | old kept | the preserved or current data of the book is removed |
| Delete an **unlinked** text (Settings, Unlinked texts) | removed | removed | preserved data removed |
| Delete the **audiobook** | the row stays as an unlinked text (the foreign key sets `book_id` to null), or is removed with "Also delete its text" (off by default) | kept or removed with the row | removed in the same transaction as the book |

Unlinking never touches the audiobook, and the player returns to the Cover view when the link
disappears. The rules are in `link/companion_text_service.dart` and `link/preserved_book_data.dart`;
the scenarios are in `features/companion-texts/unlinking-keeps-or-deletes-the-file.feature` and
`deleting-an-audiobook.feature`. Deleting a text folder that cannot be removed leaves a marker
`PendingDelete/text-<id>`; `CompanionTextService.start()` retries it at start-up and also removes
`Texts/` folders that no row refers to (a crash between copying and committing). It never touches a
folder with a committed row or a running ingest.

### Plugin-acquired texts

A text found through a plugin with the `texts` capability is a normal text with source kind
`plugin`, and the row records `plugin_id` and `plugin_item_id`. The plugin returns only a
descriptor (`getTextDownload`: one HTTPS file on its allowlist, an optional size and SHA-256, an
optional header list). It never writes a file and it can never carry a content key (a descriptor with
`contentKey` is rejected). The existing download manager fetches the file with all its usual rules
(allowlist, HTTPS, size, checksum, resume, refresh on expiry), as an entry of kind `text`, and its
`TextHandoffHandler` (`downloads/text_handoff_handler.dart`) hands the finished file to
`CompanionTextService.link` with the target audiobook, replacing an existing link because the user
confirmed it before the download began. From then on the text is the same as one added from a
file; only the card shows the plugin's name as its source. A download needs a target audiobook:
there is no way yet to store a downloaded text as unlinked.

Text downloads are quiet: they appear in the Downloads tab as "Text for <book>" and post no
notification. The handler retries transient failures, and refuses with a plain reason, and a
"remove" fix, what retrying cannot change (DRM, unsupported, too large, unsafe, unreadable, book
gone).

### Backup, restore and moving the library

The library backup has an optional section `companionTexts` (`link/companion_backup_section.dart`,
version 1). It carries link rows **without file bytes**: id, format, title, authors, language,
source, plugin id and item id, size, SHA-256, converter version, the whole-book flag, import time,
the audiobook (by id and content hash), the audiobooks whose rows were preserved by Keep file, the
manual match rows, the correction points and the reading position. Automatic matches are not
exported (they are computed again from the text). Older builds skip the section.

So a restore on another device (or another edition, see [flavours.md](flavours.md)) gives a
**link whose file is missing**. The card says "Text file missing" and offers the fix that suits the
source: **Download again** for a plugin text (through the plugin, which must still be installed and
still offer the item; otherwise the card says the text is "no longer offered by its source" and
offers Add the file again) or **Add the file again** for a device file. The file goes through the
normal ingest and `reattachFile` keeps the link, the manual matches, the corrections and the
reading position; the row takes the new folder id. If the file's SHA-256 is not the backed-up one,
nothing changes until the user confirms "Use a different file?". The restore only touches
audiobooks that the import itself wrote, drops malformed or over-limit entries (one note counts
them) and, because rows are inserted with insert-or-ignore, a second import changes nothing. The
chapter matching and the estimate are recomputed once the file is back.

Moving or relinking the audiobook's own audio files (the library's "Relocate" flow) does not touch
the text link: the link is by audiobook id, not by file path.

## Supported formats

The format is decided by the bytes, never by the file name or a declared type
(`ingest/sniff.dart`): a ZIP whose `mimetype` entry is `application/epub+zip` is an EPUB; `BOOKMOBI`
or `TEXtREAd` at offset 60 of a PalmDB header is a MOBI; anything else must decode as readable text
to be a TXT. A renamed file is read as what it is; a PDF is refused with "Golpo can link EPUB, MOBI
and TXT files". All three converters produce the same internal model (`model/text_model.dart`), so
the reader, the matcher and the position logic exist once.

The model has blocks (paragraph, heading, block quote, list, preformatted, horizontal rule, image,
table as rows of cells) holding inline spans (text, line break, emphasis, strong, subscript,
superscript, link, note reference). Each block can carry a layout of three things in steps and never
in lengths: an alignment (start, end, centre, justify), first-line indent and side margins (16 px
per step, up to 8) and space before and after (8 px per step, up to 4). Nothing else is expressible:
no colour, font family, size, URL of a resource, script or form.

| | EPUB | MOBI (MOBI 6 and KF8) | TXT |
| --- | --- | --- | --- |
| Structure | spine order; headings, paragraphs, quotes, lists, preformatted, rules, tables, images, footnotes | the same, from MOBI 6 markup or from KF8 parts assembled from skeleton and fragment tables | paragraphs split on blank lines, hard-wrapped lines reflowed |
| Chapters | navigation document or NCX table of contents, spine order as the fallback; a spine file with several contents entries is split into one chapter per entry | the NCX index, else the guide's contents page, else page breaks plus headings, else the TXT heading heuristics, else one chapter; content before the first entry is "Front matter" | scored heading detection (keyword plus ordinal, Roman numerals, short all-capital lines isolated by blank lines, contents lines removed), Project Gutenberg START and END markers bound the body, else one chapter |
| Styling | the CSS subset (below) from inline and linked local style sheets | MOBI 6: `center`, `align` and paragraph width and height become alignment, indent and space; KF8: the same CSS subset as EPUB | none (the reader's own style) |
| Images | JPEG, PNG, GIF and WebP, re-encoded and downscaled | the same, from the image records | none |
| Links | internal links and footnotes resolved to model anchors; `http` and `https` addresses kept as external links | `filepos` (MOBI 6) and `kindle:pos` (KF8) links resolved to anchors; other `kindle:` references become plain text | none |
| Metadata | title, authors, language from the package | title, authors, language from the container's metadata (EXTH) | title from the Gutenberg header if there is one |

### EPUB

An own parser, no web view. `epub/` reads `container.xml`, the package document, the spine, the
manifest and the contents, then converts each XHTML document with an allowlist
(`epub/xhtml_converter.dart`): only the elements and attributes it knows build the model, so what is
not in the allowlist cannot be expressed. Dropped: scripts, style elements (read by the CSS stage
only), frames, objects, embeds, forms and inputs, audio and video, canvases, image maps, SVG, MathML (only its `alttext` is kept), event attributes, `base`,
`meta`, `javascript:`, `data:`, `file:` and every other non-web URL, remote images and fonts
(fonts are never used). The text of an element the converter does not know is kept as plain text.

**CSS subset** (`epub/css_subset.dart`): `font-style`, `font-weight`, `text-align`, `text-indent`,
`margin` and the four `margin-*` properties, `vertical-align` (`sub`, `super`), `display: none` and
`visibility: hidden`. Selectors: type, class, id, `*`, compounds, descendant and child combinators,
comma lists; a rule with any other selector is ignored whole. `@media` applies for `all` and
`screen`. Local `@import`s are followed to depth 3. Every other property and every value that is not
a plain keyword or a number with a unit is dropped when parsed, so a URL, string, `calc()`, `var()`
or escape never reaches the model. Lengths become steps: one em is 16 px, a percentage is taken of
600 px, and the steps are clamped. The reader keeps its own font, size and line spacing; the book's
indent, alignment and spacing are applied on top of them.

Footnotes: a note reference is an internal link that the reader follows as a jump, with Back (the
model can also produce a note's first blocks, at most 8 blocks and 4,000 characters, for showing in
place, but the reader does not use it yet). A link to a place that does not exist is plain text.
An image keeps its alternative text; the reader says "Illustration" when there is none, and an
image that cannot be kept is replaced by its alternative text.

### MOBI

Built: PalmDB and MOBI headers, PalmDOC compression, HUFF/CDIC compression, uncompressed text, EXTH
metadata, image records, the INDX table of contents, MOBI 6 markup and KF8 (skeleton and fragment
tables). KF8 content goes through the same XHTML converter as EPUB. At link time the file is
refused with "This MOBI file uses an unsupported format" when its compression is not one of the
three or its text encoding is not Windows-1252 or UTF-8. A bare PalmDOC book (`TEXtREAd`) with no
markup is converted as plain text. A MOBI with a non-zero encryption type is DRM and is refused
(see DRM below). Not built: any other compression, encoding or container variant, and
anything a MOBI carries that the model cannot express (fonts, audio, video, scripts).

### TXT

`ingest/decode_text.dart` decides the encoding in this order: a byte-order mark (UTF-8, UTF-16 LE or
BE; a UTF-32 mark is refused), UTF-16 without a mark when the first 16 KiB show its NUL pattern,
strict UTF-8 (any overlong form, surrogate or truncated sequence fails the step; nothing is repaired
silently), then a small detector over Windows-1252 (also standing for ISO-8859-1), ISO-8859-15,
Windows-1250 and Windows-1251. A file with NUL bytes or many control characters, or that decodes
with more than 1 percent replacement characters (or more than 2 percent control characters), is
refused with "This file does not look like readable text". The stored original is never rewritten.

`txt/txt_convert.dart` splits paragraphs on blank lines and reflows hard-wrapped text when at least
80 percent of the lines end within 5 columns of the same width. A paragraph over 10,000 characters
or 1,000 rows is split. Chapter headings are found by a score (a line of at most 80 characters that
scores at least 6; two headings need at least 20 words between them, and fewer than two headings
gives one chapter titled with the book's title, or "Text"). A chapter over 1,000,000 characters or
50,000 blocks is split into sections.

### DRM

An EPUB whose `META-INF/encryption.xml` declares anything but font obfuscation (the IDPF and Adobe
font algorithms are allowed and the fonts are ignored) and a MOBI whose header marks any encryption
are refused with "This book is protected by DRM and cannot be used in Golpo". Golpo never handles
keys and never removes DRM (`ingest/drm_check.dart`).

## Limits

All numbers are constants in `packages/golpo_core/lib/src/companion/ingest/limits.dart`
(`CompanionTextLimits`); none is written twice. The most important:

| Limit | Value | When it is exceeded |
| --- | --- | --- |
| File size | 100 MiB (104,857,600 bytes; the messages show it as "104.9 MB", the unit the app shows sizes in); exactly that size is accepted | refused before anything is copied: "This file is too large to link (limit 104.9 MB)" |
| EPUB archive | 10,000 entries; 50 MiB per entry; 400 MiB expanded; ratio 200:1 | refused as unsafe: "This file looks unsafe" |
| Parse time | 60 s wall clock for the whole prepare and convert | the ingest fails; nothing is stored |
| Chapters | 5,000 per text. An EPUB spine over 5,000 items is refused; a TXT or MOBI with more is cut at 5,000 (with a warning) | an EPUB spine that long is refused as "This file looks unsafe"; a TXT or MOBI keeps its first 5,000 chapters |
| Chapter size | 4,000,000 characters of text, 100,000 top-level blocks, 1,000,000 nodes per chapter file | the rest of the chapter is cut and reported |
| One block | 1,000 spans, 100 links, 20,000 characters, 1,000 characters without a break opportunity | the block is split into consecutive blocks of its kind (task 2.27) |
| Images | decode at most 40 megapixels, an edge of at most 32,768 px, a file of at most 20 MiB; at most 1,000 images and 150 MiB per text; the longest edge is scaled down to 1,600 px; JPEG is re-encoded at quality 85, other formats become PNG | the image is replaced by its alternative text, with a warning; the book stays |
| XML | 4 MiB per package document, depth 128, 200,000 elements, 64 attributes per element; content documents 8 MiB, depth 256, 250,000 elements | the document or chapter fails; a failed chapter does not fail the book |
| Style sheets | 1 MiB each, 4 MiB per book, 20,000 rules | ignored, with a warning |
| MOBI | 64 MiB of decompressed text, 5,000 images, 5,000 contents entries, and bounds on the HUFF dictionary | the book is cut short or refused |

### Storage and the free-space check

Before anything is copied the pipeline asks for free space: the file's size, plus the expected
converted cache, plus a margin of 16 MiB (`space_estimate.dart`). The cache is estimated as a share
of the original (EPUB 100 percent, MOBI 100 percent, TXT 200 percent) and, because the format is not
yet known at the first step, the largest factor (200 percent) is used: a 10 MiB file needs about
46 MiB free. When the device does not report its free space the check does not refuse. If space is
short, nothing is stored and the card says "There is not enough space: N is needed and M is
available". The app asks the platform for free space (`app/lib/platform/storage/free_space.dart`).
The picker's own cache copy on Android and iOS is extra, short-lived space that is discarded once the
text is linked or the attempt ends.

Storage views show a **Companion text** line per audiobook (the linked text's original plus its
cache) and in the total (every stored text, linked or not). The size of `Texts/<id>` is measured
without following a link out of `Texts/`.

### The cache

The reader opens a chapter by reading one JSON file, never by parsing the book again. The cache is
rebuilt from the stored original, off the main isolate and with progress, when it is missing,
corrupt or written by another converter version (the version is stored with the link); a second
reader joins a rebuild that is already running, and the reading position is fitted to the new
chapter list. If the original is gone too, the reader shows the file-missing state described above.
Appearance (size, family, spacing, margins) is applied at layout time and never changes the cache.
The cache is deleted with the text.

## Flows

### Add a text from a file

On the audiobook's detail screen the **Companion text** card has two actions when no text is linked:
**Find a text** and **Add a file**. Add a file opens the system picker for EPUB, MOBI and TXT
(`app/lib/platform/text_picker/`). Dismissing the picker changes nothing. A chosen file is copied
into a staging folder with progress (cancellable), sniffed, size-checked, validated (archive guard,
DRM check, encoding), converted, and only then committed in one transaction; on any failure or
cancel the staging folder is deleted and no row exists. The card shows "Preparing the text" while
this runs and then the title, format, source ("Added from this device") and size, with **Read**,
**Change** and **Unlink**. The other card states are downloading, file missing and error with its
plain sentence (for example "This book is protected by DRM and cannot be used in Golpo.").

### Add a text from a plugin

**Find a text** opens the Link a text screen (`app/lib/features/companion_text/link/`): a search
field prefilled with the book's title and author, a format filter (All, EPUB, MOBI, TXT), results
grouped by plugin and marked "Free text", an "Already on this device" section for unlinked texts,
and **Choose a file** for the picker. With no enabled texts plugin, as in every
finished version until the user adds one, it says so, names Choose a file first and points to Settings, Plugins; offline it says so and still lists the texts on the device. Choosing a result downloads it
through the download manager (see above); it links when it is ready. A text result in the Search tab
works the same way after "Choose an audiobook", a sheet that ranks the library by title and author
similarity. Texts found on the Search tab never open a reader.

### The reader in the player's Text tab

When a book has a linked text (a link whose file is missing counts, and the tab then shows "Text file
missing"), the player header has a **Cover / Text** switch; the tab is remembered per book and goes back
to Cover the moment the link disappears. **Read** on the card opens the full-screen player on the Text tab without starting playback;
if another book is loaded, a confirmation ("Switch the player to ...?") comes first and cancelling
changes nothing. The reader (`app/lib/features/player/text/`) is a sliver list of blocks with at most
two chapters resident, a chapter title, a **Contents** sheet (the text's own chapters; a book with
one or no chapters shows "Whole text") and an **Appearance** sheet: ten font sizes from 80 to 250
percent, serif or sans, line spacing compact, normal or relaxed, and narrow, medium or wide margins.
Appearance is global, not per book. The reading position (chapter, block, character offset) is
saved a short while after the last scroll and at once on scroll end, tab leave, background and
close, and restored in the same place whatever the font size. Reader failures are caught at the
reader's boundary and never reach the audio handler; the states are loading, preparing, ready,
file missing (with the fix) and failure (with Retry and Unlink).

### Chapter matching and corrections

When a text is linked, the audio chapters and the text chapters are matched
([chapter-matching.md](chapter-matching.md) explains how and where it stops). The card says "N of M
audio chapters matched", with ", K to check" and a **Review chapter matches** screen where each audio
chapter can be given another text chapter or "No match", and **Reset to automatic** discards the
manual rows. Re-matching keeps manual rows where both chapters still exist and says how many were
dropped. A one-file audiobook with no chapters is not matched; the card says so and offers a switch
to estimate the position over the whole book (rough, off by default).

The Text tab follows the audio: while it shows **Following the audio chapter**, a change of audio
chapter moves the reader to the matched text chapter. Any scroll by hand, contents pick or internal
link sets it free and a free reader never moves on its own, including on audio
chapter changes. The position button in the top row (accent colour while following, grey while not, red
for an audio chapter without a text; each with its own icon and spoken name) turns following back on, as does switching to Cover and back. While finding the place by listening
works (below), the button is not shown and play does this; only the red button stays. For a text chapter that matches a
different audio chapter the strip below it offers **Listen from this chapter**, which seeks to that
audio chapter, keeps the play or pause state and follows; a text chapter with no audio shows "No
matching audio chapter".

Inside a matched chapter the reader scrolls to an **estimated position** by proportion of words
(no speech model in the app; the optional help of the phone's own speech recognition is described
below): nothing drawn beside the text (the page scrolls to the place), the position button named "Estimated
position, on" or "off" and an auto-scroll that only moves when the place leaves the comfortable zone
of the screen, at most every 2 seconds. Tapping a paragraph opens its action sheet: **I'm hearing
this** adds a correction point, **Listen from about here** seeks the audio to that paragraph, and
**Clear corrections for this chapter** and **Clear corrections for the whole book** (each asks to
confirm "Clear corrections?") remove the user's corrections. Links and text selection in the
paragraph still work. The numbers (zone, interval, ease-out, reduced motion) and the correction
rules are in [chapter-matching.md](chapter-matching.md).

### Finding the place by listening

On an iPhone, and on Android 13 and later, the estimate can be corrected by listening. Golpo asks once, when the text of a book
is first shown, and does nothing before a yes; the switch is "Find the place by listening" in Settings, Finding your place. When the listener plays or pauses with the Text tab showing, and when
the Text tab is opened, Golpo takes the 15 seconds of the book before the position
from the book's own file, has the phone's own speech recognition turn them into words, and searches the
text for them. Play also brings the text back to the estimated position at once, so the position button
is not shown while this works; there is no button for listening. After play and pause the sentence the audio is
in is highlighted for 3 seconds when the place is sure. A sure hit becomes an automatic correction point; an unsure one changes nothing. A sure hit
in another text chapter is only suggested, never applied.

What a contributor and a listener should know:

- **Only on the device.** The audio comes from the audiobook's file, never from the microphone, and goes to
  nothing but the system's recognition on the phone. No model is shipped; nothing is stored or logged
  of the audio or the words. When the system's recognition fails, the app log gets the name and number
  of the error, never its text. "Last attempts" in Settings, Finding your place, shows the same names and numbers for the newest 20
  attempts, with the format of the audio and without any word, title or path; it is in memory only. See [platform-config.md](platform-config.md) for the store declarations.
- **Android asks for the microphone permission,** although Golpo gives it only the book's file. Golpo explains
  that before Android asks, and switches this off on a device whose recogniser does not keep to the file.
  Before Android 13 there is no switch.
- **Only audio that is on the device.** A part of the book that is not downloaded is not listened to.
- **Some MP3 files do not qualify.** MP3 files with a variable bit rate are used only up to 7 minutes,
  because the player's clock is not exact in them. M4B, M4A, WAV and constant-rate MP3 files qualify at any length.
  Ogg files (Opus, Vorbis) do not qualify.
- **Not sure means nothing changes.**
- **Found places are in no backup,** and unlinking the text removes them, also with "Keep file". The
  listener's own points ("I'm hearing this") always win over them.
- It does nothing when a correction point is already within a minute of audio, in low power mode, on a hot
  phone, after the sleep timer, or in a chapter without an estimate.

How it works, what it needs and when it does nothing, with the reasons, is in
[chapter-matching.md](chapter-matching.md) ("Finding the place by listening"). The code is in
`packages/golpo_core/lib/src/companion/listening/` (search, policy, service, the port to the device),
`app/ios/Runner/Listening/` (the iPhone side), `app/android/app/src/main/kotlin/me/nafiulis/golpo/listening/`
(the Android side) and `app/lib/features/settings/listening_*.dart` (the switch
and the last attempts).

### Links in book text

A link inside the book that points into the book (a footnote, a contents entry) moves the reader,
with an internal Back. A link to a web address does nothing by itself: it opens the sheet "Open this
link?", which shows the **full address** as selectable text and the host in its ASCII (punycode) form,
and warns when the host is written with look-alike characters. Only **Open** passes the address to
`url_launcher`, in the external system browser (never an in-app web view). Only `http` and `https`
addresses are ever offered; `file:`, custom schemes and anything the host name check cannot vouch
for are ignored without a message. If nothing can open the address the reader says "Could not open
the link".

### Unlink, replace and delete

**Change** on a linked card asks "Replace the text?" (the old text stays under Unlinked texts; its
position, matches and corrections for this audiobook are discarded). **Unlink** asks for **Keep
file**, **Delete file** or Cancel, with the consequences written in the dialog. The audiobook's delete
dialog has an **Also delete its text** option, off by default and shown only when the book has a
text. Settings, **Unlinked texts** (a row in the group "Text and summaries", which says how many there are) lists every
unlinked text with format and size, the total, **Link to a book** (a picker of audiobooks that have no
text) and **Delete** (asks first and says it cannot be undone); its empty state explains that a text
appears there after Unlink with Keep file. Outcomes are announced to screen readers and every target
is at least 44 points.

## Security

Every text file is untrusted, whether the user picked it or a plugin delivered it. A hostile or broken
book can fail only its own link; it can never run code, touch the network, write outside staging or
interrupt playback.

- **The archive.** The EPUB archive guard (`ingest/epub_archive_guard.dart`) allows only the
  entries an EPUB needs and rejects absolute paths and `..`, symbolic links and special files, nested
  archives, colliding or overlapping entries, odd or look-alike characters in names, and anything over
  the entry-count, per-entry, expansion and ratio limits, before writing a byte. A damaged archive,
  zip64, a split or password-protected archive and compression methods other than stored and deflate
  are refused as "This book could not be read". Only files with a content extension are extracted
  (scripts, executables, fonts, SVG, audio, video and unknown types are skipped silently, so an SVG
  image is dropped before the converter sees it). It extracts only into the staging folder, which
  is deleted on any failure.
- **The XML parser.** `epub/xml_reader.dart` wraps the pure-Dart `xml` package's event parser
  (owner decision of 2026-12-22). The input is a string, the package does no I/O, so nothing can be
  loaded from a file or the network. A DOCTYPE with an internal subset (the only place an entity can
  be defined) is refused; an external identifier is skipped unread; an entity declared in the book
  is never honoured. References decode only through a fixed table (the five XML names, the HTML5
  names built into the package and character references), so nothing expands beyond one short
  string per reference. Depth, element, attribute and character counts are bounded during parsing.
  A tolerant HTML mode exists for content documents only, bounded by the number of repairs and by
  document size.
- **No scripts, no remote resources.** The converters are allowlists (above); the model cannot
  express a script, a style URL, a frame or a remote image, and the reader draws images only from
  files in the cache (`Image.file`), so opening a text makes no network request. The reader security tests
  (`app/test/features/player/text/security_test.dart`, `packages/golpo_core/test/companion/reader_security_test.dart`)
  check that remote images and style sheets are omitted and external links need a confirmation.
- **Images.** The header is read first; an image over the limits is refused before any pixel buffer
  exists; the format found in the bytes must match the declared one; EXIF orientation is baked in and
  metadata is stripped.
- **Untrusted strings.** Titles and contents entries are cleaned before they are shown or spoken
  (control and bidirectional override characters removed, length cut). External addresses are
  shown in full and in ASCII before opening.
- **Plugins.** A text descriptor has one file, an HTTPS URL on the plugin's allowlist, at most 100 MiB
  and never a content key; the host downloads it, the plugin does not.
- **DRM.** Rejected, never circumvented.
- **Isolation.** Conversion runs in a worker isolate with a time budget and cancellation; the reader
  is wrapped in an error boundary that cannot reach the audio handler.

The tests are tagged `security`: `fvm dart test --tags security` in `packages/golpo_core` and
`packages/golpo_plugin_host`, `fvm flutter test --tags security` in `app`.

- The hostile corpus, end to end through the link service: `test/companion/hostile_corpus_test.dart` of `golpo_core` (zip
  slip, zip bomb, recursive entities, DRM EPUB and MOBI, a binary file named `.txt`, an oversize file, a wrong
  extension, a truncated archive).
- The reader and the converters with every HTTP client and socket refused and counted: the two reader security tests
  named above.
- A content key in a plugin's answer, from the plugin's code to the download queue:
  `packages/golpo_plugin_host/test/security/text_content_key_path_test.dart`. The answer is refused before anything is
  queued, stored or logged. Fields the contract does not know (`drm`, `licenseUrl`, a key inside `file`) do not refuse
  the answer: they are dropped, and a file that is protected is refused when it is linked. The download manager also
  refuses key material on a text by itself (`textContentKey`).
- The list is complete: `packages/golpo_core/test/security/companion_security_index_test.dart` reads the specs, the feature
  files, the corpus files and the tests. It fails when a scenario in security words (rejected, unsafe, DRM, content key,
  network request and the like) has no running scenario tagged `@security`, when a test uses a hostile builder or calls
  its input hostile without the tag, and when a tagged one is skipped. A new corpus file is added to its list.

## What is not built yet

- The fuzz tests for the three parsers (task 2.21, `make fuzz`, run on the developer machine).
- The end-to-end journey on the iOS simulator (task 5.2), the fault-injection tests and the device
  checklist (tasks 5.3 to 5.5). The journey itself is `companion-text` of `make e2e-android`
  ([device-tests.md](device-tests.md)); the host runs it in `make check`.
- Not planned: fixed-layout EPUB, MathML, audio and video overlays, scripting, a web view, search
  inside a book, annotations, a dictionary, sentence-level alignment or a speech model of our own (the optional use of the phone's own recognition is built, see "Finding the place by listening"), text bytes in
  a backup, and any DRM handling.
- The Project Gutenberg plugin (`plugins/org.golpo.gutenberg/`) is a demonstration with a frozen
  catalogue. Development builds have it; no finished version does (owner decision of 2026-12-27), so there a
  text comes from a file or from a plugin that the user added.

## Where the code differs from the design

The design (`design.md`) is binding for intent; these are the places where the code, which this page
follows, is different:

- **Word index.** D16 says `chapters/words.json` is "referenced from the link row"; the row has no
  such column, the file is found by its place beside the cache.
- **Texts from a download need a book.** The design allows a target "book id or unlinked"; the hand-off
  handler refuses an entry with no audiobook (`text-book-gone`).
- **Chapter limit.** The design lists no chapter cap; the code allows 5,000 and cuts or refuses
  beyond it.
- **Per-block limits and the images cap** (1,000 images, 150 MiB, 1,600 px) are additions of
  tasks 2.5 and 2.27.

## Tests and features

- Feature files: `features/companion-texts/` (`@domain` and `@widget`; the widget copies are generated
  into `app/test/bdd/features/` by `tools/bdd/sync-features.sh`).
- Domain steps: `packages/golpo_core/test/steps/companion_texts_steps.dart`; widget steps:
  `app/test/steps/`.
- Unit tests: `packages/golpo_core/test/companion/` (ingest, converters, link service, storage,
  backup) and `app/test/features/companion_text/`, `app/test/features/player/text/`.
- Run everything with `make bdd`.
