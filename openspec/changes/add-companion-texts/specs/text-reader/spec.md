# Spec Delta

## Purpose

Defines the Text tab inside the full-screen player and how companion texts (EPUB, MOBI, TXT) are rendered, styled, positioned and kept safe, so a listener can read along without leaving the player.

## ADDED Requirements

### Requirement: Cover and Text switch in the player
When the audiobook has a linked text, the full-screen player header SHALL show a Cover / Text switch. Selecting Text SHALL show the reader in place of the cover while every control of the player stays reachable and operable. In portrait and in landscape (phone and tablet) the reader SHALL reach from the header to the bottom edge of the screen, the controls SHALL lie over it on one panel (see "Player controls over the text"), the title and author SHALL be hidden and not read by a screen reader while Text is on, and the reader's own title row SHALL carry the chapter; there SHALL be no column of controls beside the text. The Cover tab SHALL look the same with and without a text. The Text tab's follow indicator and "Listen from this chapter" strip SHALL be at least 48 points tall at every text size. Books without a text SHALL show no switch.

#### Scenario: Switch appears with a text
- **GIVEN** a book with a linked text
- **WHEN** the player opens
- **THEN** the header shows a Cover / Text switch with Cover selected

#### Scenario: Text keeps controls visible
- **WHEN** the user selects Text
- **THEN** the reader replaces the cover and the scrubber, transport and control row stay visible and playback is unaffected

#### Scenario: No text, no switch
- **GIVEN** a book without a linked text
- **WHEN** the player opens
- **THEN** no Cover / Text switch is shown

#### Scenario: Switch is remembered per book
- **GIVEN** the user left the player on Text
- **WHEN** the same book's player is reopened
- **THEN** the Text tab is selected

### Requirement: Player controls over the text
The Text tab SHALL show the player controls on one panel at the lower edge of the screen, in portrait and in landscape, with the text of the book going on under it. From the top the panel SHALL hold: previous chapter, the chapter name (which opens the chapter list) and next chapter; the time played, the scrubber and the time left in the chapter; then speed, sleep timer, skip back, play or pause, skip forward, bookmarks and output. Speed SHALL show its value, the others an icon without a word; each SHALL keep the spoken label it has under Cover and a target of at least 44 by 44 points. A running sleep timer SHALL show its time left, and the time left in the book SHALL be part of the scrubber's spoken label. Where "Landscape and tablet layout" asks for a single slim row, the row SHALL hold the chapter steps, skip back, play or pause, skip forward and the scrubber, and each other control SHALL be on it or at most one more tap away.

The panel SHALL be glass: the theme's `raised` colour at 45% over a blur of 12 of what is behind it, the same glass as the mini player's. Words and times on it SHALL have the full text colour. Its text SHALL keep a contrast of at least 4.5 to 1 and its icons 3 to 1 whatever lies behind it: over a picture or a cover where 45% is too little the glass SHALL cover more, as far as needed, without flicker while it scrolls, and go back after it. It SHALL be solid where the system asks for high contrast. Not more than one blur SHALL be drawn at a time. Its content SHALL keep clear of the system's bar at the bottom edge. With large text the panel SHALL grow, and its rows wrap, so that nothing is cut off; its content SHALL never take more than half of the screen, and scroll inside then.

The part of the text under the panel SHALL NOT count as visible: the followed place, a found place, a jump and the highlight SHALL land above the panel, the last line of the text SHALL scroll clear of it, and messages, questions and the Back control SHALL appear above it.

#### Scenario: The text goes on under the panel
- **GIVEN** the Text tab is open in portrait while a book plays
- **WHEN** the user scrolls to the end of the text
- **THEN** the text is visible under the panel on the way and its last line ends above the panel

#### Scenario: The followed line stays above the panel
- **GIVEN** the reader is following in portrait with the controls over the text
- **WHEN** the audio advances past the last line above the panel
- **THEN** the reader scrolls and the followed line is above the panel

#### Scenario: Every control is on the panel
- **WHEN** the Text tab is open in portrait at 100 and at 200 percent text
- **THEN** every control of the player is on the panel with its spoken label and a target of at least 44 by 44 points

#### Scenario: High contrast makes the panel solid
- **GIVEN** the system asks for high contrast
- **WHEN** the Text tab is open in portrait
- **THEN** nothing of the text shows through the panel

### Requirement: Reader chrome and gestures
The reader SHALL scroll vertically by touch, SHALL show the current text chapter title, a button to open the text table of contents, and the appearance button. Scrolling SHALL NOT trigger player gestures such as swipe down to dismiss, which SHALL apply only from the player header.

#### Scenario: Scroll without dismissing
- **WHEN** the user swipes down inside the text area while not at the top
- **THEN** the text scrolls and the player stays open

#### Scenario: Contents list
- **WHEN** the user opens the text contents
- **THEN** a list of the text's chapters opens with the current chapter highlighted and choosing one jumps to it

#### Scenario: Contents unavailable
- **GIVEN** a TXT with no detectable chapters
- **WHEN** the contents button is used
- **THEN** it shows a single entry "Whole text"

### Requirement: EPUB rendering
EPUB SHALL be rendered from its spine in reading order, supporting reflowable XHTML with headings, paragraphs, emphasis, lists, block quotes, tables as simple grids, line breaks, preformatted text, images, and a CSS subset (font style and weight, text alignment, indentation, margins, sub and superscript). Unsupported CSS SHALL be ignored without error.

#### Scenario: Basic book
- **WHEN** a standard Gutenberg EPUB is opened
- **THEN** chapters appear in spine order with headings, paragraphs and italics

#### Scenario: Unsupported styling
- **WHEN** an EPUB uses CSS floats and absolute positioning
- **THEN** its text still renders as a single readable column

#### Scenario: Images
- **WHEN** a chapter has an inline illustration
- **THEN** it renders scaled to the column width with its alternative text as the accessibility label

#### Scenario: Fixed-layout EPUB
- **WHEN** the EPUB declares a fixed layout
- **THEN** it is rendered as reflowable text from its content documents and images are placed in reading order

### Requirement: EPUB navigation and internal links
The reader SHALL build the text table of contents from the EPUB navigation document or NCX, falling back to spine items, SHALL follow internal links and footnote references within the book, and SHALL offer a "Back" affordance after following an internal link.

#### Scenario: Table of contents from navigation document
- **WHEN** the EPUB has a navigation document with 24 entries
- **THEN** the contents list shows those 24 entries in order

#### Scenario: Follow a footnote
- **WHEN** the user taps a note reference
- **THEN** the reader jumps to the note and a Back control returns to the previous place

#### Scenario: Broken internal link
- **WHEN** a link targets a missing anchor
- **THEN** nothing navigates and the reader stays in place

### Requirement: MOBI rendering
Non-DRM MOBI files (including KF8 content in a MOBI container) SHALL be converted on the device to the same internal text model as EPUB, preserving text, headings, emphasis, images and the table of contents when present. A MOBI whose content cannot be decoded SHALL be rejected at link time, not at reading time.

#### Scenario: MOBI opens like EPUB
- **WHEN** a non-DRM MOBI of a novel is linked
- **THEN** the Text tab shows its chapters and images in the same reader with the same appearance controls

#### Scenario: MOBI without a table of contents
- **WHEN** the MOBI has no table of contents
- **THEN** chapters are detected from headings and page breaks, falling back to the TXT heuristics

#### Scenario: Undecodable MOBI
- **WHEN** a MOBI uses an unsupported compression scheme
- **THEN** linking fails with "This MOBI file uses an unsupported format" and nothing is linked

### Requirement: TXT rendering and chapter detection
TXT SHALL be rendered as paragraphs split on blank lines, with hard-wrapped lines re-flowed when most lines share a fixed width. Chapters SHALL be detected heuristically from lines such as "Chapter 5", "CHAPTER V", "Part Two", numbered or all-capital headings surrounded by blank lines, and the Project Gutenberg start and end markers, falling back to one chapter.

#### Scenario: Chapter headings detected
- **WHEN** a TXT contains "CHAPTER I." through "CHAPTER XXVII."
- **THEN** 27 text chapters are detected with those titles

#### Scenario: Hard-wrapped lines are reflowed
- **WHEN** a TXT has lines wrapped at 72 columns
- **THEN** paragraphs reflow to the screen width instead of breaking at 72 columns

#### Scenario: No headings
- **WHEN** a TXT has no recognisable headings
- **THEN** the whole text is one chapter titled with the book title

### Requirement: Appearance settings
The reader SHALL offer font size (at least 8 steps from 80 to 250 percent), serif or sans family, line spacing (compact, normal, relaxed) and margin width, applied immediately and kept across books. The reader theme SHALL follow the app theme (dark ink and amber, or light) and meet 4.5 to 1 contrast. Settings SHALL not alter the saved reading position's place in the text.

#### Scenario: Change font size
- **WHEN** the user increases the font size two steps
- **THEN** the text reflows immediately and the paragraph at the top of the view stays at the top

#### Scenario: Setting persists
- **WHEN** the user picks sans and relaxed spacing and later opens another book's Text tab
- **THEN** that book also uses sans and relaxed spacing

#### Scenario: Theme follows the app
- **WHEN** the app switches from dark to light
- **THEN** the reader background and text colours switch accordingly with at least 4.5 to 1 contrast

### Requirement: Reading position is saved per book
The reader SHALL save the position (text chapter, paragraph and offset within it) per audiobook, on scroll end, on leaving the Text tab, on backgrounding and on closing the player, and SHALL restore it when the Text tab is next opened in free-reading mode. The position SHALL survive font-size changes and app restarts.

#### Scenario: Restore after restart
- **GIVEN** the user read to paragraph 40 of chapter 6 and force-quit the app
- **WHEN** the Text tab is reopened
- **THEN** the reader shows the same paragraph at the top

#### Scenario: Positions are per book
- **WHEN** two books each have a saved reading position
- **THEN** each restores its own

#### Scenario: Position after replacing the text
- **WHEN** the link is replaced by another text
- **THEN** the reading position resets to the estimated paragraph of the matching chapter of the audio position, or its beginning when there is no estimate

### Requirement: Ebook content is never executed or fetched
The reader SHALL NOT execute scripts, evaluate event handlers, embed web content, load frames or plugins, or fetch any remote resource named by the book. Remote images and stylesheets SHALL be omitted, external links SHALL open only after a confirmation that shows the full address, and file or custom-scheme links SHALL be ignored.

#### Scenario: Script in an EPUB
- **WHEN** an XHTML file contains a script element and an `onclick` handler
- **THEN** neither runs and the visible text still renders

#### Scenario: Remote image
- **WHEN** a chapter references `https://tracker.example/pixel.gif`
- **THEN** no network request is made and nothing is drawn in its place

#### Scenario: External link
- **WHEN** the user taps a link to `https://example.org/page`
- **THEN** a confirmation shows the full address and the page opens in the system browser only after the user confirms

#### Scenario: Offline reading makes no requests
- **WHEN** a book is read with network monitoring on
- **THEN** no network request is made by the reader

### Requirement: Large-book performance
Opening a book's Text tab SHALL show the first screen within 1 second for a 5 MB text on the reference device, using a pre-converted per-chapter cache, SHALL parse in a background isolate, and SHALL keep scrolling at the display refresh rate with at most two chapters resident in memory. Conversion SHALL occur once, at link time, with visible progress.

#### Scenario: Open a large book
- **GIVEN** a 5 MB EPUB with 120 chapters already linked
- **WHEN** the Text tab opens
- **THEN** the first screen is shown within 1 second

#### Scenario: Conversion progress at link time
- **WHEN** a large book is linked
- **THEN** the card shows conversion progress and playback is not interrupted

#### Scenario: Scroll stays smooth
- **WHEN** the user scrolls through a chapter of 100,000 words
- **THEN** no frame exceeds the frame budget in the performance test

#### Scenario: Cache rebuilt after corruption
- **WHEN** the converted cache is missing or fails its integrity check
- **THEN** it is rebuilt from the stored file on opening with a progress indicator

### Requirement: Screen reader support and text scaling
The reader SHALL expose text in reading order with headings marked as headings, images with alternative text, links as links, and chapter changes announced; the reader controls SHALL have labels and 44 by 44 point targets. System text scaling SHALL combine with the reader's own font size without clipping the player controls.

#### Scenario: Headings navigable
- **WHEN** a screen reader user navigates by heading
- **THEN** each chapter and section heading is reachable as a heading

#### Scenario: Chapter change announced
- **WHEN** the Text tab moves to a new chapter
- **THEN** a polite announcement states "Chapter 7, <title>"

#### Scenario: Large system text
- **GIVEN** system text size is 200 percent
- **WHEN** the Text tab is open
- **THEN** the transport controls remain visible and the text area scrolls

#### Scenario: Image without alt text
- **WHEN** an image has no alternative text
- **THEN** it is exposed as "Illustration" with its position among the images

### Requirement: Landscape and tablet layout
In landscape the text SHALL lie over the whole width of the window with the controls on the panel at the bottom, as in portrait; in a window too low for the two rows (a phone on its side) the panel SHALL be a single slim row in which every control stays reachable. The text SHALL be limited to a comfortable column width (at most about 70 characters) and centred, and rotation SHALL preserve the reading position and playback.

#### Scenario: Rotate on a phone
- **GIVEN** the Text tab is open in portrait
- **WHEN** the device rotates to landscape
- **THEN** the controls lie on one slim row at the bottom over the text, the same paragraph stays in view and playback is not interrupted

#### Scenario: Tablet column
- **WHEN** the Text tab opens on a 12-inch tablet
- **THEN** the text column does not exceed the comfortable width and is centred

### Requirement: Reader states and failures
The Text tab SHALL show distinct states: loading, ready, converting, "Text file missing" with a fix action, and "This text could not be opened" with Retry and Unlink. A reader failure SHALL never stop or interrupt playback.

#### Scenario: File missing
- **GIVEN** the linked file was removed from storage
- **WHEN** the Text tab opens
- **THEN** it shows "Text file missing" with "Download again" or "Add the file again" and playback is unaffected

#### Scenario: Reader crash is contained
- **WHEN** the converter throws while opening a chapter
- **THEN** the Text tab shows the failure state with Retry and Unlink and the audio keeps playing

### Requirement: Gutter and paragraph actions in the Text tab
The reader SHALL keep an empty margin gutter at the start of the text, with nothing drawn in it, so that the text keeps its width (the bar that once stood there is gone: see chapter-matching, "Nothing is drawn beside the text"), SHALL open "I'm hearing this" and "Listen from about here" when a paragraph is tapped without requiring a long-press, and SHALL keep link taps, text selection and appearance settings working. The estimate itself is defined in chapter-matching.

#### Scenario: Gutter at any font size
- **WHEN** the user picks the largest font size and widest margins
- **THEN** the empty gutter keeps its width and does not overlap text

#### Scenario: Tap a paragraph
- **WHEN** the user taps a paragraph that contains no link
- **THEN** a small action sheet offers both paragraph actions with 44 by 44 point targets and dismisses on tap outside
