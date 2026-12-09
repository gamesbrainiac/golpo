# Design

## Context

See proposal.md (Why). This change sits on `bootstrap-foundation` (BDD harness, shell, tokens), `add-library` (Drift database and migration list, repository, storage root, delete flow, storage usage views, backup), `add-playback` (player layout, `BookTimeline`, chapter list, player accessibility), `add-plugin-runtime` (the `texts` capability, `PluginGateway.searchTexts` and `getTextDownload`, text descriptor validation: runtime tasks 4.15 to 4.18), `add-search-and-downloads` (search coordinator and sources, download manager and hand-off, book detail screen) and `add-reference-plugins` (SDK and bundling). Requirements live in `specs/companion-texts`, `specs/text-reader`, `specs/chapter-matching` and `specs/plugin-gutenberg`; this document explains how.

Hard constraints from the project context: one text per audiobook; chapter-level matching plus an estimated in-chapter position by proportion of words (no speech model); companions only (Golpo is not an ebook reader); reading happens in a Text tab inside the player; no DRM; plugins return descriptors and never write files; no sentence-level alignment and no speech model.

Code placement:

| Area | Location |
| --- | --- |
| Link model, `CompanionTextService`, validation and sniffing, archive guard, encoding detection, internal text model, EPUB/MOBI/TXT readers, chapter cache, chapter matcher, reading position | `packages/golpo_core/lib/src/companion/` (`link/`, `ingest/`, `model/`, `epub/`, `mobi/`, `txt/`, `matching/`, `position/`) |
| Drift tables `companion_texts`, `text_chapter_matches`, `text_reading_positions` and their migration | `packages/golpo_core/lib/library/db/migrations/` (registered with the library list) |
| Backup section for links | `packages/golpo_core/lib/library/backup/` (new `companionTexts` section) |
| Text search source and text download kind | `packages/golpo_core/lib/src/search/`, `packages/golpo_core/lib/src/downloads/` |
| Card, Link a text, choose-audiobook sheet, match correction, unlinked texts | `app/lib/features/companion_text/` |
| Text tab, reader widgets, appearance sheet, follow indicator | `app/lib/features/player/text/` (hooks into `app/lib/features/player/`) |
| File picker glue | `app/lib/platform/incoming_files/` (existing) and `app/lib/platform/text_picker/` |
| Gutenberg plugin, fixtures, bundling | `plugins/org.golpo.gutenberg/`, `tools/bundle-plugins.sh` |
| `texts` SDK types, conformance suite and docs | `packages/plugin_sdk/` |
| Gherkin | `features/companion-texts/`, `features/text-reader/`, `features/chapter-matching/`, `features/plugin-gutenberg/` |
| Fixtures (small EPUB, MOBI, TXT, hostile archives, golden chapter lists) | `packages/golpo_core/test/fixtures/companion/` |

## Goals / Non-Goals

**Goals:**
- All parsing, validation, matching and follow-mode policy is pure Dart in `golpo_core`, runs in isolates and is tested with fixtures; Flutter code only renders the internal model and reports gestures.
- A hostile or broken ebook can fail only its own link; it can never run code, touch the network, write outside staging or interrupt playback.
- One internal text model for all three formats so the reader, matcher and position logic exist once.

**Non-Goals:**
- Pixel-faithful EPUB rendering, fixed layout, MathML, audio or video overlays, scripting, or any web view.
- Text search inside the book, annotations, dictionary, and any sentence-level alignment or speech model (an estimated position by word proportion is in scope, D16).
- Storing text bytes in the library backup.

## Decisions

### D1. Data model: files on disk, links in Drift
A text file is stored once under `<storage root>/Texts/<textId>/original.<ext>` (resolved by the library's relative-path guard) with a converted cache in `Texts/<textId>/chapters/<n>.json`. Table `companion_texts` (id, nullable `book_id` unique, format, title, authors, language, source kind `device` or `plugin`, plugin id, plugin item id, size, sha256, converted version, whole_book_estimate flag, imported_at). A row with no `book_id` is an unlinked text. `text_chapter_matches` (book id, audio chapter index, text chapter index nullable, origin `auto` or `manual`, confidence) and `text_reading_positions` (book id, text chapter, block index, char offset, updated_at) are keyed by book; `text_correction_points` (D16) is created in the same first migration. One row per `book_id` enforces "one text per audiobook" in the schema, not only in UI. Alternative: embedding links in the books table, rejected because unlinked texts and replace need an independent lifetime.

### D2. Ingestion pipeline as a cancellable isolate job
`CompanionTextService.ingest(source)` runs stages in a worker isolate: copy or download into staging, sniff, size check, format validation (archive guard, DRM check, encoding detection), conversion to the internal model and chapter cache, chapter list extraction, then a transaction that commits files and rows and (for replace) swaps links. Any failure deletes staging; the previous link is only altered in the final transaction, so failure leaves it intact. Progress is a stream for the card.

### D3. Format sniffing and limits
Sniffing reads magic bytes, not names: ZIP signature plus `mimetype` entry equal to `application/epub+zip` means EPUB; `BOOKMOBI` or `TEXtREAd` at offset 60 of a PalmDB header means MOBI; otherwise the bytes must decode as text (D6) to be TXT. Limits are constants in `golpo_core/lib/src/companion/limits.dart`: file 100 MB (same as the plugin descriptor ceiling), 10,000 archive entries, 50 MB per entry, 400 MB expansion, ratio 200:1, image decode capped at 40 megapixels with downscaling, parse wall-clock 60 s.

### D4. EPUB reader: own parser, no web view
Parse `container.xml`, the package document, spine, navigation document or NCX, using an XML parser with DTD and external entities disabled and an entity-expansion cap, and an HTML5-tolerant parser for content documents. XHTML is converted to the internal model: blocks (heading, paragraph, quote, list item, code, image, table-as-rows, rule) containing inline spans (text, emphasis, strong, sub, sup, link, note reference). A CSS subset (the properties named in the spec) is resolved with a small cascade for inline and linked local stylesheets; everything else is ignored. Scripts, frames, objects, forms, remote URLs and event attributes are dropped at conversion, so the model cannot express them. Alternatives: a WebView (script and network exposure, no per-WebView memory limits, hard to follow chapters and text-scale, rejected); `flutter_widget_from_html` (broad HTML surface, remote loading defaults, rejected); a ready-made EPUB package (unknown limits and wide surface; audited cost exceeds owning the subset). Font obfuscation entries in `encryption.xml` are tolerated and the fonts ignored; anything else means DRM and rejection.

### D5. MOBI converter
A pure Dart reader for PalmDB with MOBI 6 and KF8 headers: record 0 header (compression: none, PalmDOC LZ77, or HUFF/CDIC; encryption type must be 0), text records with trailing-entry flags, EXTH metadata, image records, INDX for the table of contents. KF8 content is read via the skeleton/fragment tables into XHTML and then passed through the EPUB converter, so MOBI becomes the same internal model. Unsupported compression or any non-zero encryption type is a link-time rejection. Alternative: shelling out to a native converter such as libmobi through FFI; rejected for a new native dependency and memory-safety exposure when a Dart reader in an isolate is adequate for DRM-free books.

### D6. TXT decoding and structure
Decoding order: BOM, strict UTF-8, then a small detector choosing among Windows-1252, ISO-8859-1/15, Windows-1250/1251 and UTF-16 without BOM by byte statistics; more than 1 percent replacement characters rejects. Paragraphs split on blank lines; hard-wrap reflow when at least 80 percent of lines are within 5 columns of the same width. Chapter detection is a scored line classifier (keyword plus ordinal, Roman numerals, all-capital short lines isolated by blank lines, table-of-contents lines deduplicated against later headings) with the Project Gutenberg START and END markers bounding the body and marking front and back matter.

### D7. Per-chapter cache and rendering
Each chapter is serialised once into a compact JSON block list (`chapters/<n>.json`, with images extracted to `chapters/img/` and downscaled), so opening is a file read, not a re-parse. The reader is a Flutter sliver list over blocks with `RichText`/`TextSpan` and `Image.file`, at most two chapters resident, built in `app/lib/features/player/text/`. Appearance (size, family, spacing, margins) is applied at layout time and never changes the cache. Reading position is stored as chapter, block index and character offset, so font-size changes keep the top paragraph. Cache `converted version` lets a new converter version rebuild lazily. Alternative: converting on every open, rejected for the 1 second budget.

### D8. Chapter matching algorithm
Pure Dart in `matching/`, deterministic. Step 1 normalise titles: Unicode fold, lowercase, strip punctuation and the words chapter/part/book/section in the languages of the plugin set (English first, extensible table), parse digits, number words and Roman numerals to an ordinal. Step 2 classify front and back matter by keyword table (title page, contents, preface, copyright, licence, end credits, opening credits, and the Gutenberg markers) and exclude them from ordinal alignment. Step 3 score every audio-text pair: exact normalised title 1.0, equal ordinal 0.9, token Jaccard scaled to 0.7, otherwise 0. Step 4 find the best monotonic alignment with dynamic programming over scores with a gap penalty (so order is respected and one coincidence cannot jump the sequence); when no pair scores above 0.3 and counts are equal after excluding front and back matter, match in order and tag the summary "matched by order". Step 5 mark a match uncertain if score is below 0.7 or neighbours disagree on offset. Output is a list of pairs with origin `auto` and confidence. Alternative: embeddings or fuzzy libraries, rejected as heavy and nondeterministic; sentence-level audio-text alignment and speech models are non-goals by product decision; D16 adds only an estimated position inside a matched chapter.

### D9. Follow mode as a small state machine
`TextFollowController` (core, Dart) takes streams of audio chapter changes (from `BookTimeline`/engine), reader scroll events and user actions, and holds `following` or `free`. Rules: audio chapter change while `following` moves the reader to the matched text chapter; any manual scroll (inside or beyond the current chapter), contents navigation or an internal link set `free`, and in `free` the reader never moves on its own, including on audio chapter changes (owner decision); tapping the "Estimated position" toggle, switching Cover and back to Text, and "Listen from this chapter" set `following`; tapping the toggle while `following` sets `free`. There is only `following` and `free`; there is no paused sub-state. Opening the Text tab reads the saved reading position and the current audio chapter and applies the spec's rule (saved position wins only when it lies in the chapter matched to the playing audio chapter). The estimate and scroll policy are specified in D16. Pure and unit-tested with fake streams.

### D16. Estimated in-chapter position (proportional, with correction points)
Product-owner decision: inside a matched chapter the Text tab scrolls to an estimate; no sentence alignment, no speech model.

Index: at link time the converter (D7) adds, per text chapter, a word-offset index: for each block its first counted word offset, and the chapter's counted word total. Words are counted with a simple Unicode word-break rule; blocks classified as front or back matter by D8 (for example a licence or "Produced by" header inside a chapter) are not counted. It is stored as `chapters/words.json` beside the cache and referenced from the link row, so it is rebuilt with the cache and by a converter version bump. Offsets are in words, so font size, system text scale and margins never change it.

Mapping: pure Dart in `packages/golpo_core/lib/src/companion/position/` (`word_index.dart`, `position_map.dart`). `PositionMap` holds the anchors for one matched chapter: chapter start (0 s, word 0), the user's correction points, chapter end (duration, total words). `estimate(audioMs)` finds the segment by binary search and interpolates linearly in words, then finds the block by binary search on the index; `inverse(block)` does the reverse for "Listen from about here". With no corrections it is the single segment start to end, i.e. the fraction rule. Inputs are chapter-relative position and duration only, never speed or wall-clock time. A one-file book without chapters uses one chapter spanning the whole text body.

Corrections: table `text_correction_points` (book id, audio chapter id, audio ms, text block, word offset, created at) in the Drift migration of task 1.2, owned by `CompanionTextService`. Insertion keeps both audio ms and word offset strictly increasing: a new point deletes every existing point whose audio is later but word offset earlier, or audio earlier but word offset later (it contradicts them), then inserts. Rows are cascaded on unlink, replace and match change of that chapter, appear in the `companionTexts` backup section, and are cleared per chapter or per book by service methods. Property tests assert monotonicity, round trip within one block, and clamping.

Scroll policy (`AutoScrollPolicy`, pure Dart in `packages/golpo_core/lib/src/companion/position/`, driven from `app/lib/features/player/text/` which owns the ScrollController and marker): position updates are sampled at 1 Hz from `BookTimeline`. A scroll is issued only if the estimated block leaves a comfortable zone (between 15 and 65 percent of the viewport height), at least 2 seconds since the last scroll, and for a backward move only if the block is out of view; the target puts the block at about 30 percent of the viewport with a 400 ms ease-out, or an instant jump when reduced motion is on. Any user drag sets `free` (D9), and `free` never moves, including on audio chapter changes; only the "Estimated position" toggle, a Cover and back switch or "Listen from this chapter" set `following` again. The marker is a painted gutter mark tied to the block, not a text style. For screen readers, no focus is moved; the the "Estimated position" toggle semantics action does it.

Books without chapters: a one-file audiobook without chapters gets no estimate unless the user opts in per book (owner decision); when on, it uses whole-book proportion over the text body (front and back matter excluded). Drift over hours is larger, so the switch is labelled rough and correction points are the remedy. The opt-in flag is stored with the link. Editing a chapter match discards correction points only for the chapters whose match changed. Several files act as chapters (D8); unmatched chapters get nothing.

Alternatives: forced alignment with a speech model (accurate, but heavy models, language coverage, battery and a product-owner non-goal); proportion by characters (punctuation and long words skew it; words track speech time better); proportion by paragraphs (dialogue-heavy text has very short paragraphs, badly skewed). Binary search over a prefix array was chosen over scanning for constant cost.

Risks and mitigations: uneven pace and pauses give local drift, mitigated by the "about here" wording, the dead band so small error does not make the page jump, and correction points. Spoken intros (LibriVox disclaimers, "This is a LibriVox recording") shift the whole chapter; correction points absorb it, and a later change may let plugins declare intro lengths per source (out of scope here). Edition differences (abridged audio, extra prefaces, different chapter splits) are partly handled by matching exclusions and the uncertain flag, and by corrections; a wrong match is fixed on the review screen, which discards that chapter's corrections. Cost is negligible: index built once at link time, O(log n) per update, no audio-thread work.

### D10. Player integration
The player body in `app/lib/features/player/` exposes a slot in the cover area; the header gains a Cover / Text segmented control (visible only when `CompanionTextService` reports a ready link for the loaded book). The text area is a sibling of the cover widget so transport, scrubber and the control row layout from `add-playback` are untouched. Dismiss gestures remain bound to the header. Landscape and tablet layouts reuse the existing breakpoints. Reader failures are caught at the reader boundary and never propagate to the audio handler.

### D11. Plugin text discovery and download
`TextSearchSource` implements `SearchSource` (from `add-search-and-downloads`, which specifies the sections, the "Free text" badge and default-on querying) over `PluginGateway.searchTexts`; the Link a text screen reuses the same source with the query prefilled. Downloading calls `getTextDownload`, then enqueues a single-file entry of kind `text` (the `kind` and hand-off registry are owned by `add-search-and-downloads`) in the existing `DownloadManager`, so allowlist enforcement, HTTPS, size and checksum verification, resume, refresh on expiry, network policy and background transfer are reused unchanged. This change registers the `text` handler, which calls `CompanionTextService.ingest` with the target book id or "unlinked" carried in the entry. Text entries are quiet: Downloads tab only, no progress notification, Live Activity or ready notification. Text entries appear in the Downloads tab with the label "Text for <book>". Alternative: a separate text downloader, rejected as duplicate policy code.

### D12. Backup, deletion and storage
The backup gains an optional `companionTexts` section (link rows without bytes: book identity hash, title, format, source, file hash, manual match rows, correction points, whole-book flag, reading position). The library backup format is forward-extensible with optional sections, so no version bump is needed and older builds skip the section. Restore recreates rows with state `fileMissing`. Deleting an audiobook runs inside the library delete flow: link, matches and position are removed in the same transaction, and the text file is kept as unlinked unless the checkbox is set. Storage views add a "Companion text" line from `companion_texts.size` plus cache size.

### D13. Project Gutenberg plugin: access method and policy
The plugin (`plugins/org.golpo.gutenberg/`, TypeScript, built with `packages/plugin_sdk/`) queries the official OPDS catalogue feed at `www.gutenberg.org/ebooks/search.opds/` (Atom/OPDS XML, parsed with a tolerant tag reader inside the plugin) and downloads from the canonical `www.gutenberg.org/cache/epub/<id>/` and `www.gutenberg.org/ebooks/<id>.<format>` locations. It identifies itself with a Golpo `User-Agent`, spaces requests by at least 2 seconds, caps itself at 2 requests per call and caches for an hour. **Release gate, decided before the plugin is built (task 4.12):** Project Gutenberg's published robot and mirror policy restricts automated access to the website and prefers its offline catalogue feeds and mirrors for bulk use. Before release the product owner SHALL confirm the plugin's access pattern against the then-current policy and terms (task in the Gutenberg group); if it is not permitted, the fallback in order of preference is (a) a signed slim catalogue snapshot built in CI from Gutenberg's official `pg_catalog.csv` feed and shipped as a plugin asset or fetched from static hosting we own, with downloads from an official mirror host named in the policy, (b) a third-party aggregator API, which would add its domain to the plugin's allowlist and needs separate review. The spec and tasks are written so that only the plugin's `src/` and manifest domains change in the fallback. Alternative: scraping search result pages, rejected as explicitly discouraged for robots.

### D14. SDK additions for `texts`
`packages/plugin_sdk/` gains `searchTexts`/`getTextDownload` types, a `texts` conformance suite (valid shapes, dropped items, descriptor rejection cases, rate-limit mapping), a texts walkthrough in the author docs and a template flag. These are tasks in this change because the SDK is owned by `add-reference-plugins` and that change's task list is not reopened here.

### D15. Security summary
Threats and mitigations: malicious EPUB (zip slip, bombs, entity expansion, script, remote fetch, huge images): D3 and D4, all in an isolate with a time and memory budget; malicious plugin text descriptor: runtime contract validation (no content key, one file, allowlist, 100 MB); DRM: rejected, not circumvented; privacy: no network calls from the reader, external links need confirmation; denial of service on the player: reader isolated from the audio isolate and wrapped in an error boundary. Security tests are tagged and listed in tasks group 2 and 1.

## Risks / Trade-offs

- [Project Gutenberg may not permit the plugin's access pattern] -> release gate and fallback in D13; domain list and `src/` are the only places that change.
- [EPUB in the wild is messy; rendering may look imperfect] -> subset documented in the author-facing help; fixtures from varied real books; unsupported styles ignored; reading, not typography, is the goal.
- [MOBI/KF8 parser is substantial new code] -> corpus tests with generated and sample files, fuzzing in nightly CI, link-time rejection of anything not understood, MOBI may slip behind EPUB and TXT without blocking them (tasks are separable).
- [Heuristic chapter detection in TXT and loose titles reduce match quality] -> uncertain-match marking, manual correction screen, deterministic golden fixtures.
- [Follow mode jumping the text while reading is irritating] -> auto-scroll uses a dead band and a minimum interval, any manual scroll or manual chapter navigation turns following off and the text stays put; tapping the "Estimated position" toggle returns (D9, D16).
- [Estimate drifts: uneven narration pace, spoken intros such as LibriVox disclaimers, edition differences] -> see D16 risks; the marker says "about here", correction points fix drift locally, and no highlight implies precision.
- [Converted cache doubles storage] -> counted in storage views, deleted with the text, rebuilt on demand.
- [Backup without file bytes surprises users] -> restore states say exactly what is missing and offer the fix.

## Migration Plan

Additive Drift migration (four new tables) registered with the library list; no rewrite of existing data. Rollback uses the pre-migration database copy made by the library runner. New backup section is optional and skipped by builds that do not know it. The Gutenberg plugin is seeded on first launch for new installs and by "Restore built-in plugins" for existing ones; existing installs receive it through the next registry or app update.

## Open Questions

- Default reader typography values and the exact front/back matter keyword table for non-English titles can be tuned during implementation without changing the specs.
- Whether Gutenberg's policy permits the OPDS access pattern is a release gate (D13), tracked as a task, not a spec decision.
