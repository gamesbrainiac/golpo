# Proposal

## Why

Many listeners follow an audiobook with the book open: to check a name, re-read a passage or follow a dense chapter. Public-domain titles in particular exist as both free audio (LibriVox) and free text (Project Gutenberg). Golpo can serve that need without becoming an ebook reader: one companion text linked to an audiobook, readable inside the player while the transport controls stay under the thumb, and tied to the audio at chapter level so the text follows the listening.

## What Changes

- Add companion texts: one EPUB, MOBI or TXT file can be linked to an audiobook, from the book detail screen, either chosen from the device or found through an enabled plugin with the `texts` capability (entry points `searchTexts` and `getTextDownload`, defined in `add-plugin-runtime`). Text results also appear in unified search (sections, badge and default-on querying are specified in `add-search-and-downloads`) and lead to choosing which audiobook to link. Downloads go through the host download pipeline; files are validated (format sniffing, size limit, zip-bomb and path-traversal safety, text encoding detection, DRM rejection) before they are linked. Replace, unlink (keep or delete the file), an "unlinked texts" list, storage accounting, backup of links, audiobook deletion and offline behaviour are covered.
- Add the text reader: a Text tab inside the full-screen player (a Cover / Text switch in the player header) in which the text takes the place of the cover while the chapter button, scrubber, transport and control row stay visible. Renders EPUB (reflowable XHTML/CSS subset), non-DRM MOBI (converted on device to the same internal model) and TXT (heuristic chapter detection), with appearance settings, a per-book saved reading position, no script execution or remote fetching, large-book performance, screen reader support, text scaling and landscape or tablet layout.
- Add chapter matching: automatic matching of text chapters to audio chapters (normalised titles, ordinals, order, tolerance for front and back matter), a match summary, a manual correction screen, a Text tab that follows the audio chapter by default, "Listen from this chapter" and the "Estimated position" toggle. Inside a matched chapter the Text tab auto-scrolls to an estimated position (audio fraction mapped to the same fraction of the chapter's words), shows a subtle "about here" margin marker, pauses on manual scroll, and offers "I'm hearing this" correction points (piecewise-linear, persisted, backed up) and "Listen from about here". Chapter matching stays at chapter level; there is no sentence-level alignment and no speech model in the app. Finding the place by listening, with the speech recognition of the device, is the later change `locate-by-listening` (owner decision of 2026-12-27).
- Add the first-party Project Gutenberg plugin (`org.golpo.gutenberg`) as a demonstration `texts` provider: it searches a frozen copy of Gutenberg's catalogue shipped inside the plugin (downloaded once, never refreshed), is bundled and enabled by default in development builds, and is in no finished version (owner decision of 2026-12-27).

Out of scope:
- Sentence- or word-level alignment, highlighting along with the narration, any speech model or forced alignment, and text-to-speech. Only an estimated paragraph position by word proportion is in scope here; the change `locate-by-listening` adds automatic correction points with the speech recognition of the device.
- Plugin-declared intro lengths (for example LibriVox disclaimers) to improve the estimate: a later addition.
- Golpo as a standalone ebook reader: no text library, no opening a text without an audiobook, no sharing or purchasing ebooks.
- More than one text per audiobook, formats other than EPUB, MOBI and TXT (no PDF, AZW3 with DRM, CBZ), and any DRM-protected ebook or DRM circumvention.
- Annotations, highlights, dictionary lookup, in-book search across the whole text (a later change), and cloud sync of reading position.
- The `texts` plugin contract itself (change `add-plugin-runtime`) and author SDK internals beyond the texts additions listed in the design (change `add-reference-plugins`).
- Running any server or job: the Gutenberg catalogue is never refreshed (no weekly job, no snapshot hosting, no snapshot signing key), and the plugin is not shipped for real use.

## Capabilities

### New Capabilities
- `companion-texts`: the linking model and flows: card on the book detail screen, Link a text screen, plugin and unified-search discovery, download and validation, replace and unlink, unlinked texts, storage, backup, deletion and offline behaviour, accessibility.
- `text-reader`: the Text tab in the player and the rendering of EPUB, MOBI and TXT, appearance, reading position, safety, performance, accessibility and layout.
- `chapter-matching`: automatic and manual matching of text chapters to audio chapters, the follow-the-audio behaviour of the Text tab, and the estimated in-chapter position (auto-scroll, marker, correction points, "Listen from about here").
- `plugin-gutenberg`: the first-party Project Gutenberg `texts` plugin.

### Modified Capabilities

None. The `texts` capability and its entry points are added to the unarchived change `add-plugin-runtime` in place (plugin-package, plugin-host-api and plugin-management specs, tasks 1.12, 4.15 to 4.18 and 6.12).

## Impact

- New domain code in `packages/golpo_core/lib/src/companion/` (link model, text ingestion and validation, internal text model, EPUB/MOBI/TXT readers, chapter matching, word-offset index and position mapping in `position/`, reading position) with no Flutter imports; new Drift tables and a migration registered with the library migration list.
- New UI in `app/lib/features/companion_text/` (card, Link a text, match correction, unlinked texts) and `app/lib/features/player/text/` (Text tab, reader, appearance sheet); small changes to the player header and book detail screen.
- New first-party plugin `plugins/org.golpo.gutenberg/`, additions to `packages/plugin_sdk/` for `texts` types, conformance and docs, and a texts search source for the Search tab.
- Registers the `text` hand-off handler with the download manager, adds an optional library backup section, creates the library-audiobook mode of the book detail screen, extends the library delete flow and storage usage views.
- New Gherkin features under `features/companion-texts/`, `features/text-reader/`, `features/chapter-matching/`, `features/plugin-gutenberg/`, and fixtures (sample EPUB, MOBI, TXT, hostile archives, a small sample of the Gutenberg catalogue file).
- Depends on `bootstrap-foundation`, `add-library`, `add-playback`, `add-plugin-runtime`, `add-search-and-downloads` and `add-reference-plugins` (SDK and bundling).
