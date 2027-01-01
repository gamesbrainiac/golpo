# Spec Delta

## Purpose

Defines how one companion text (EPUB, MOBI or TXT) is linked to an audiobook, found on the device or through `texts` plugins, downloaded and validated, replaced, unlinked and stored, so a listener can read along without Golpo becoming a general ebook reader.

## ADDED Requirements

### Requirement: One companion text per audiobook
An audiobook SHALL have at most one linked companion text. A text file MUST NOT be opened or read except through the audiobook it is linked to. Linking SHALL never alter the audiobook's files, chapters, position or metadata.

#### Scenario: First link
- **GIVEN** an audiobook with no companion text
- **WHEN** the user links a valid EPUB to it
- **THEN** the audiobook has exactly one linked text and its playback position is unchanged

#### Scenario: Link does not alter the audiobook
- **GIVEN** an audiobook with edited metadata and 12 chapters
- **WHEN** a text is linked and then unlinked
- **THEN** the title, author, cover, chapters and position are exactly as before

#### Scenario: No standalone reading
- **WHEN** the user browses the Library tab, Search tab and Settings
- **THEN** no control opens a text that is not linked to an audiobook

### Requirement: Companion text card on the book detail screen
The book detail screen of a library audiobook SHALL show a "Companion text" card. Unlinked, it SHALL offer "Find a text" and "Add a file". Linked, it SHALL show the text title, its source (a plugin name or "Added from this device"), its size, the chapter-match summary and the actions Read, Change and Unlink.

#### Scenario: Unlinked card
- **GIVEN** an audiobook with no linked text
- **WHEN** the book detail screen opens
- **THEN** the card shows "Find a text" and "Add a file" and no Read action

#### Scenario: Linked card
- **GIVEN** a book linked to "Dracula" (EPUB, 1.1 MB, from Project Gutenberg) with 24 of 24 chapters matched
- **WHEN** the book detail screen opens
- **THEN** the card shows the title, "Project Gutenberg", "1.1 MB", "24 of 24 audio chapters matched" and Read, Change and Unlink

#### Scenario: Card is accessible
- **WHEN** a screen reader focuses the linked card
- **THEN** it reads title, source, size and match summary as one sentence and each action is a separate 44 pt target with a label naming the book

### Requirement: Read opens the Text tab
Read SHALL open the full-screen player on the Text tab for that audiobook. If another book is loaded, the host SHALL ask before switching, and SHALL NOT start playback by opening the text.

#### Scenario: Read from the card
- **GIVEN** a linked book that is not playing
- **WHEN** the user taps Read
- **THEN** the player opens for that book with the Text tab selected and playback remains paused

#### Scenario: Another book is playing
- **GIVEN** book A is playing and book B has a linked text
- **WHEN** the user taps Read on book B
- **THEN** a confirmation asks whether to switch the player to book B and nothing changes if the user cancels

### Requirement: Link a text screen
Find a text and Change SHALL open the "Link a text" screen. It SHALL offer "Choose a file" (system picker restricted to EPUB, MOBI and TXT), a search field prefilled with the audiobook's title and author that searches all enabled `texts` plugins, a format filter (All, EPUB, MOBI, TXT), results grouped by plugin, and an "Already on this device" section of unlinked texts.

#### Scenario: Search prefilled
- **GIVEN** an audiobook titled "Dracula" by "Bram Stoker"
- **WHEN** the Link a text screen opens
- **THEN** the search field contains "Dracula Bram Stoker" and the search starts automatically over enabled `texts` plugins

#### Scenario: Results grouped by plugin
- **GIVEN** two enabled `texts` plugins
- **WHEN** both answer
- **THEN** results appear in one section per plugin, each with its name, in the order set in plugin management

#### Scenario: Format filter
- **WHEN** the user selects the EPUB filter
- **THEN** only results offering EPUB remain and each shows its EPUB size when known

#### Scenario: No texts plugin enabled
- **GIVEN** no enabled plugin has the `texts` capability
- **WHEN** the screen opens
- **THEN** it explains that no text source is enabled, that a file from the device can be chosen and that a plugin can offer texts, links to Settings, Plugins, and still offers "Choose a file"

#### Scenario: The search field is hidden while no texts plugin is enabled
- **GIVEN** no enabled plugin has the `texts` capability
- **WHEN** the screen opens
- **THEN** the search field "Search for a text" is not on the screen and not in the reading order of a screen reader (nothing is announced for it), and the heading "No text source is enabled", its hint, "Choose a file" and the link to Settings, Plugins stay; while the list of plugins is still loading the field is not shown either, so it never flashes

#### Scenario: The search field is shown while a texts plugin is enabled
- **GIVEN** an enabled plugin has the `texts` capability
- **WHEN** the screen opens
- **THEN** the search field is shown, filled in with the audiobook's title and author, and "Choose a file" is still offered

#### Scenario: A texts plugin enabled while the screen is open brings the search field back
- **GIVEN** the screen is open and no enabled plugin has the `texts` capability
- **WHEN** a plugin with the `texts` capability is enabled
- **THEN** the search field appears, filled in with the audiobook's title and author, and the search starts; when the last such plugin is disabled while the field has focus, focus moves to "Choose a file" and the keyboard closes

### Requirement: Choosing a file from the device
"Add a file" and "Choose a file" SHALL open the system file picker for EPUB, MOBI and TXT. A chosen file SHALL be copied into app storage and validated before it is linked. The copy SHALL be cancellable, and the original file SHALL never be modified or moved.

#### Scenario: Pick a valid EPUB
- **WHEN** the user picks a valid EPUB of 2 MB
- **THEN** the file is copied, validated, linked, and the card shows its title and size

#### Scenario: Cancel the picker
- **WHEN** the user dismisses the system picker
- **THEN** nothing is copied and the screen is unchanged

#### Scenario: Unsupported file chosen
- **WHEN** the user picks a PDF
- **THEN** the screen shows "Golpo can link EPUB, MOBI and TXT files" and links nothing

### Requirement: Unlinked texts on this device
Texts that remain on the device without a link SHALL be listed in "Already on this device" with title, source, format and size, SHALL be linkable to the current audiobook in one tap, and SHALL be manageable (delete) from a Settings, "Unlinked texts" list that also shows total size.

#### Scenario: Link an unlinked text
- **GIVEN** an unlinked text "Dracula" on the device
- **WHEN** the user taps it from the Link a text screen of the Dracula audiobook
- **THEN** it is linked without downloading or copying again

#### Scenario: Delete unlinked texts
- **WHEN** the user deletes one text from the Unlinked texts list and confirms
- **THEN** its file and records are removed and the total size updates

#### Scenario: Empty unlinked list
- **GIVEN** no unlinked texts
- **WHEN** the list opens
- **THEN** it shows an empty state explaining that unlinked texts appear here after Unlink with "Keep file"

### Requirement: Texts in unified search
The Search tab SHALL query enabled `texts` plugins and show their results in a section per plugin, each result marked with a "Free text" badge and its formats. Choosing a text result SHALL open "Choose an audiobook" listing library books ranked by title and author similarity, and linking SHALL start the download for the chosen book.

#### Scenario: Text section appears
- **WHEN** the user searches "dracula" with Project Gutenberg enabled
- **THEN** a "Project Gutenberg" text section lists results with "Free text" badges below audiobook sections

#### Scenario: Choose an audiobook
- **WHEN** the user taps a text result
- **THEN** a sheet lists library audiobooks with the best title match first and a "Link to this book" action per row

#### Scenario: Empty library
- **GIVEN** the library has no audiobooks
- **WHEN** the user taps a text result
- **THEN** the sheet explains that a text needs an audiobook to link to and offers no download

#### Scenario: Book already has a text
- **GIVEN** the chosen audiobook already has a linked text
- **WHEN** the user links the new result
- **THEN** the replace confirmation is shown before anything is downloaded

### Requirement: Downloading a text through the host
A text chosen from a plugin SHALL be obtained by calling `getTextDownload` and handing the descriptor to the host download pipeline, which SHALL enforce the plugin's allowlist, HTTPS, the size limit and any declared checksum. The plugin SHALL never write files. Progress and failure SHALL be shown in the card and in the Downloads tab.

#### Scenario: Successful download and link
- **WHEN** the user links a Gutenberg EPUB of 1.1 MB
- **THEN** the host downloads it, validates it, links it and the card shows a linked state

#### Scenario: Network drops mid-download
- **WHEN** connectivity is lost during the transfer
- **THEN** the card shows "Waiting for network", the transfer resumes when connectivity returns, and nothing is linked until validation passes

#### Scenario: Checksum mismatch
- **WHEN** the file's SHA-256 differs from the descriptor
- **THEN** the file is discarded, nothing is linked and the card shows "The download was damaged. Try again."

#### Scenario: Plugin removed mid-download
- **WHEN** the plugin is disabled or removed during the transfer
- **THEN** the transfer is cancelled, partial files are deleted and the card returns to its previous state

### Requirement: Validation of every text file
Before linking, the host SHALL identify the format by content rather than by file name, reject files above 104.9 MB (104,857,600 bytes), reject unreadable or empty books, and report a specific reason. Declared and detected formats that disagree SHALL be resolved in favour of the detected one when it is EPUB, MOBI or TXT, otherwise rejected.

#### Scenario: Format sniffed by content
- **WHEN** a file named `book.txt` is actually an EPUB archive
- **THEN** it is treated as EPUB and linked

#### Scenario: Oversize file
- **WHEN** a file of 150 MB is chosen
- **THEN** it is rejected with "This file is too large to link (limit 104.9 MB)" and nothing is stored

#### Scenario: Corrupt or empty book
- **WHEN** an EPUB has no readable chapters
- **THEN** it is rejected with "This book could not be read" and the previous link, if any, is unchanged

#### Scenario: Unknown content
- **WHEN** a binary file with no recognised signature is chosen
- **THEN** it is rejected with a message naming the supported formats

### Requirement: Archive safety for EPUB files
EPUB archives SHALL be read with a strict reader that rejects absolute paths, `..` segments, symbolic links and nested archives escaping the book, limits entries to 10,000, any single entry to 50 MB and total expansion to 400 MB with a compression-ratio cap, and never extracts to a path outside a staging area.

#### Scenario: Path traversal entry
- **WHEN** an EPUB contains an entry named `../../x.xhtml`
- **THEN** the file is rejected as unsafe and nothing is written outside staging

#### Scenario: Zip bomb
- **WHEN** an EPUB would expand beyond 400 MB or a ratio above 200 to 1
- **THEN** reading stops at the limit and the file is rejected as "This file looks unsafe"

#### Scenario: Entity expansion
- **WHEN** an XHTML file declares recursive XML entities
- **THEN** parsing is refused for that file without expanding them and the book is rejected if no readable chapter remains

### Requirement: Text encoding detection for TXT
A TXT file SHALL be decoded by byte-order mark, then strict UTF-8, then a detector choosing between common legacy encodings, and SHALL be stored unchanged. If decoding needs more than 1 percent replacement characters, the file SHALL be rejected as unreadable text.

#### Scenario: UTF-8 with BOM
- **WHEN** a UTF-8 file with a BOM is linked
- **THEN** the BOM is not shown and accented characters render correctly

#### Scenario: Legacy encoding
- **WHEN** a Windows-1252 file with curly quotes is linked
- **THEN** the quotes render correctly

#### Scenario: Binary data named .txt
- **WHEN** a file named `x.txt` decodes with more than 1 percent replacement characters
- **THEN** it is rejected with "This file does not look like readable text"

### Requirement: DRM-protected files are rejected
A MOBI or EPUB that is encrypted, uses a DRM scheme or carries encrypted content other than font obfuscation SHALL be rejected with a clear message. Golpo SHALL NOT attempt to remove or bypass DRM, and no key SHALL ever be requested or stored for a text.

#### Scenario: DRM-protected MOBI
- **WHEN** the user picks a MOBI whose header marks encryption
- **THEN** it is rejected with "This book is protected by DRM and cannot be used in Golpo" and nothing is linked

#### Scenario: DRM-protected EPUB
- **WHEN** an EPUB contains `META-INF/encryption.xml` with content encryption other than font obfuscation
- **THEN** it is rejected with the same message

#### Scenario: Obfuscated fonts are allowed
- **WHEN** an EPUB's encryption file lists only font obfuscation
- **THEN** the book is accepted and the obfuscated fonts are ignored

### Requirement: Replacing a link
Linking a text to an audiobook that already has one SHALL require confirmation naming both texts. After confirmation the new text SHALL be validated before the old link is removed; if validation fails the old link SHALL be unchanged. The replaced text SHALL be kept as an unlinked text unless the user chooses to delete it. Chapter matches SHALL be recomputed and manual corrections of the old text discarded.

#### Scenario: Replace with confirmation
- **WHEN** the user links a new text over an existing one and confirms
- **THEN** the new text becomes the link, matches are recomputed and the old text appears under unlinked texts

#### Scenario: New text fails validation
- **WHEN** the replacement is a DRM-protected file
- **THEN** the old link and its matches remain unchanged

#### Scenario: Cancel replacement
- **WHEN** the user cancels the confirmation
- **THEN** no download or copy starts

### Requirement: Unlinking keeps or deletes the file
Unlink SHALL ask the user to choose "Keep file" or "Delete file", with Cancel. "Keep file" turns the text into an unlinked text and PRESERVES, for that audiobook and that text, the chapter matches (manual match rows included), the correction points and the reading position, so that linking the same text to the same audiobook again restores them. "Delete file" removes the file, the converted cache and all of that data. Preserved data SHALL be removed when the file is deleted, when the audiobook is deleted, and when another text takes the audiobook's link. Linking the kept text to a different audiobook SHALL start fresh for that pair and carry nothing over. The audiobook SHALL be unaffected, and the player SHALL return to the Cover view.

#### Scenario: Unlink and keep
- **WHEN** the user unlinks and chooses Keep file
- **THEN** the card shows the unlinked state and the text appears under unlinked texts

#### Scenario: Unlink and delete
- **WHEN** the user unlinks and chooses Delete file
- **THEN** the file and all derived data are removed and storage usage drops accordingly

#### Scenario: Relinking the kept text restores its data
- **GIVEN** an audiobook linked to a text with chapter matches, correction points and a reading position
- **WHEN** the user unlinks and keeps the file, then links the same text to the same audiobook again
- **THEN** the chapter matches, correction points and reading position are restored

#### Scenario: Relinking the kept text to another audiobook starts fresh
- **GIVEN** an audiobook whose text was unlinked with Keep file
- **WHEN** the user links that text to a different audiobook
- **THEN** the different audiobook has no chapter matches, correction points or reading position

#### Scenario: Deleting the kept file removes its preserved data
- **GIVEN** an audiobook whose text was unlinked with Keep file
- **WHEN** the user deletes the unlinked text
- **THEN** the preserved data of the audiobook is removed

#### Scenario: Deleting the audiobook removes its preserved data
- **GIVEN** an audiobook whose text was unlinked with Keep file
- **WHEN** the user deletes the audiobook
- **THEN** the preserved data of the audiobook is removed

#### Scenario: Another text taking the link removes preserved data
- **GIVEN** an audiobook whose text was unlinked with Keep file
- **WHEN** the user links a different text to the audiobook
- **THEN** the preserved data of the audiobook is removed

#### Scenario: Unlink while the Text tab is open
- **GIVEN** the player shows the Text tab
- **WHEN** the link is removed
- **THEN** the player shows the Cover view and the Text switch is hidden

### Requirement: Storage accounting
Text files and their derived caches SHALL count in per-book and total storage usage, shown as a separate "Companion text" line, and SHALL be available offline. Before a copy or download the host SHALL check free space for the file plus its converted cache.

#### Scenario: Per-book usage
- **GIVEN** a book with 300 MB of audio and a 2 MB text
- **WHEN** the user opens the book's storage view
- **THEN** it shows audio and companion text lines separately

#### Scenario: Not enough space
- **WHEN** free space is below the file size plus cache estimate
- **THEN** linking is refused with the amount needed and nothing is stored

### Requirement: Library backup includes links
The library backup SHALL include each link: audiobook identity, text title, format, source (plugin id and item id, or "device"), file hash, manual chapter corrections, "I'm hearing this" correction points, the whole-book estimate choice and reading position, but not the text file. Restore SHALL reattach links and show "Text file missing" with "Download again" for plugin sources or "Add the file again" for device files.

#### Scenario: Export includes links
- **WHEN** the user exports a backup of a library with 3 linked texts
- **THEN** the backup lists 3 links and contains no text file bytes

#### Scenario: Restore with plugin source
- **WHEN** a backup is restored on a new device and the plugin is installed
- **THEN** the card shows "Text file missing" with "Download again" and a download restores the text with the saved corrections

#### Scenario: Restore with device file
- **WHEN** the link's source was a local file
- **THEN** the card shows "Add the file again" and accepts a file whose hash matches or asks to confirm a different one

### Requirement: Deleting an audiobook
Deleting an audiobook SHALL remove its link, matches and reading position. The delete confirmation SHALL offer "Also delete its text" (off by default); when off, the text is kept as an unlinked text.

#### Scenario: Delete and keep text
- **WHEN** the user deletes a linked audiobook and leaves the option off
- **THEN** the audiobook is deleted and its text appears under unlinked texts

#### Scenario: Delete both
- **WHEN** the option is on
- **THEN** the audiobook, text file and derived data are all removed

### Requirement: Offline behaviour
Linked texts SHALL be fully usable offline. Without network, Find a text SHALL show plugin sections as offline while still offering "Choose a file" and unlinked texts, and text downloads SHALL wait for connectivity.

#### Scenario: Reading offline
- **GIVEN** a linked text and airplane mode
- **WHEN** the user opens the Text tab
- **THEN** the text opens and all reader controls work

#### Scenario: Search offline
- **GIVEN** airplane mode
- **WHEN** the Link a text screen opens
- **THEN** plugin sections say "Offline" and file and unlinked options remain available

### Requirement: Accessibility of linking flows
Every control in the linking flows SHALL have a label and role, a 44 by 44 point target, and keyboard and screen reader operability; progress and outcomes SHALL be announced; the screens SHALL reflow at 200 percent text size without clipping.

#### Scenario: Result row semantics
- **WHEN** a screen reader focuses a text result
- **THEN** it reads title, author, language, formats with sizes and "Free text" as one phrase

#### Scenario: Outcome announced
- **WHEN** a link completes or fails
- **THEN** a live-region announcement states the result, for example "Text linked to Dracula"

#### Scenario: Large text
- **GIVEN** system text size is 200 percent
- **WHEN** the Link a text screen is opened
- **THEN** no text is clipped and every action remains reachable

### Requirement: A book's card shows whether it has a text
The library SHALL show a white open-book symbol on a dark, slightly see-through disc at the top end corner of the cover of every book card that has a linked companion text, and nowhere else. The symbol SHALL be decoration: no control of its own, no target, left out of the semantics, and a fixed size that does not grow with the text size. It SHALL appear and go away as texts are linked, unlinked or removed, without a reload. A text that is not linked yet (conversion or download unfinished) SHALL show nothing. Folders SHALL never show it. The card's spoken label SHALL say "has a text" after the source and before the progress.

#### Scenario: Card of a book with a text
- **GIVEN** the library has a book with a linked text
- **WHEN** the library is shown
- **THEN** the card of that book shows the text symbol at the top end corner of its cover

#### Scenario: Card of a book without a text
- **GIVEN** the library has a book with no text
- **WHEN** the library is shown
- **THEN** the card of that book shows no text symbol

#### Scenario: Linking and unlinking change the card
- **GIVEN** the library is shown with a book that has no text
- **WHEN** a text is linked to the book, and later unlinked from it
- **THEN** the symbol appears on its card when the text is linked and goes when it is unlinked, with no reload

#### Scenario: Folders show no text symbol
- **GIVEN** the library has a folder whose books have linked texts
- **WHEN** the library is shown
- **THEN** the card of the folder shows no text symbol

#### Scenario: Text symbol is spoken
- **GIVEN** a book with a linked text
- **WHEN** a screen reader focuses its card
- **THEN** the label reads the title, author, source, "has a text" and the progress as one phrase, and the symbol itself is not a separate node

#### Scenario: Text symbol at large text size
- **GIVEN** system text size is 200 percent
- **WHEN** the library shows a book with a linked text
- **THEN** the symbol keeps its size and place and nothing overlaps or is clipped
