# Spec Delta

## Purpose

Defines the Search tab: a single search box that queries the local library and every enabled plugin at once and presents the results grouped by source with clear availability, so a listener can find any book they own or could get without knowing where it lives.

## ADDED Requirements

### Requirement: Single search box over all sources
The Search tab SHALL present one search field that, for each submitted query, queries the local library and every enabled plugin that declares the search or texts capability, all concurrently. Disabled plugins, plugins with neither capability and plugins the user excluded from search SHALL NOT be queried.

#### Scenario: Query fans out to all eligible sources
- **WHEN** the library and two enabled search plugins exist and the user searches "dracula"
- **THEN** the library and both plugins each receive the query once, in parallel

#### Scenario: Ineligible plugins are skipped
- **WHEN** one plugin is disabled and another declares only the account capability
- **THEN** neither is called and neither appears as a section or filter chip

#### Scenario: Excluded plugin is skipped
- **WHEN** the user has switched "Include in search" off for a plugin
- **THEN** that plugin is not queried and shows no section

#### Scenario: No eligible plugins
- **WHEN** no plugin is enabled for search
- **THEN** only library results are shown with a note "Add a plugin to search catalogues" linking to the plugin list

### Requirement: Texts plugins in search
Enabled plugins with the `texts` capability SHALL be queried like other sources, by default, and shown in their own section after the audiobook sections, each result carrying a "Free text" badge and its formats. Choosing a text result opens the audiobook chooser defined in `add-companion-texts`.

#### Scenario: Gutenberg is queried by default
- **WHEN** the user searches "dracula" on a fresh install of a development build, which has the Project Gutenberg plugin
- **THEN** Project Gutenberg receives the query and its section shows results with "Free text" badges below the audiobook sections

#### Scenario: Text source can be excluded
- **WHEN** the user turns "Include in search" off for Project Gutenberg
- **THEN** it is not queried and shows no section

#### Scenario: Text result is labelled
- **WHEN** a screen reader focuses a text result
- **THEN** it reads title, author, source, "free text" and the formats

### Requirement: Choosing search sources
The user SHALL be able to switch "Include in search" on or off for each search-capable plugin from the Search tab's sources sheet and from the plugin's settings, with the choice persisted and defaulting to on. The sheet SHALL state that the query text is sent to each included plugin's declared domains.

#### Scenario: Toggle persists
- **WHEN** the user turns a plugin off in the sources sheet and restarts the app
- **THEN** the plugin is still excluded

#### Scenario: Privacy note shown
- **WHEN** the sources sheet opens
- **THEN** it lists each search or texts plugin with the domains it can contact and the note about query text

#### Scenario: Toggle is accessible
- **WHEN** a screen reader focuses a toggle
- **THEN** it reads "Include Mock Store in search, on" with a 44 pt target

### Requirement: Query normalisation and minimum length
The host SHALL trim whitespace and collapse internal runs of whitespace before querying, and SHALL NOT query any source until the query holds at least 2 non-space characters. Queries SHALL be capped at 200 characters before being sent to any plugin.

#### Scenario: Short query does nothing
- **WHEN** the user types a single character
- **THEN** no source is queried and the tab shows recent searches

#### Scenario: Whitespace is normalised
- **WHEN** the user types "  bram   stoker "
- **THEN** every source receives the text "bram stoker"

#### Scenario: Overlong query is truncated
- **WHEN** the user pastes 500 characters into the field
- **THEN** sources receive only the first 200 characters

### Requirement: Debounce and stale query cancellation
The host SHALL query the library 300 ms and plugins, which call web services, 2 seconds after the last keystroke, and every source immediately on the keyboard search action, with no second query when a wait would have ended. When the query changes, the host SHALL cancel in-flight source calls and SHALL NOT render results that belong to a previous query.

#### Scenario: Typing is debounced
- **WHEN** the user types five characters with 100 ms between keystrokes
- **THEN** the library is queried once, for the full text, 300 ms after the last keystroke, and each plugin once, for the full text, 2 seconds after it

#### Scenario: A pause shorter than the wait asks no plugin
- **WHEN** the user pauses for 1.9 seconds and then types on
- **THEN** no plugin is asked for the first text

#### Scenario: Stale response never shows
- **WHEN** a plugin answers query "drac" after the user has changed the text to "dracula"
- **THEN** the "drac" results are dropped and the screen shows only "dracula" results

#### Scenario: Submit skips the debounce
- **WHEN** the user presses the keyboard search action before 2 seconds have passed
- **THEN** sources are queried immediately and no second query is issued when the timer would have fired

#### Scenario: Cancellation reaches the plugin
- **WHEN** the query changes while a plugin call is pending
- **THEN** the host cancels that call so the plugin's pending host operations are aborted

### Requirement: Short queries ask plugins only on Search
The host SHALL ask plugins by itself only when the query holds at least 3 letters, counted as a person sees them. With fewer, the keyboard search action SHALL still ask them. The search of the Link a text screen SHALL follow the same waits, memory and refresh.

#### Scenario: A short title waits for Search
- **WHEN** the user types "It" and stops typing
- **THEN** no plugin is asked until the user presses the keyboard search action, which asks them immediately

### Requirement: Library results while typing
The library SHALL answer while plugins wait, and its results SHALL stay in place when the plugins are asked and when their sections arrive. The screen SHALL NOT show an empty page or a loading state for a plugin that was not asked, and SHALL NOT announce again what it announced for the query.

#### Scenario: Library answers while plugins wait
- **WHEN** the user types "dracula" and has stopped for 1 second
- **THEN** the library's results show, with the line "Plugins are searched when you stop typing" and "Search now" after them, and no plugin has been asked

#### Scenario: Library results stay in place when plugins answer
- **WHEN** the plugins are asked and answer after the library's results were shown
- **THEN** every library result is where it was

### Requirement: Line about waiting plugins
While plugins wait the screen SHALL say so in one line after the library's results, with a "Search now" control of at least 44 pt that does the same as the keyboard search action. The line SHALL NOT be shown when no plugin can search, and SHALL NOT be announced.

#### Scenario: The line of a short query says what to do
- **WHEN** the user types "It" and activates "Search now"
- **THEN** the line said that plugins are searched by themselves from 3 letters on, and the plugins are asked immediately

#### Scenario: No line without a plugin that can search
- **WHEN** no plugin is enabled for search and the user types "dracula"
- **THEN** no line about waiting plugins is shown

### Requirement: Remembered plugin results
The host SHALL remember the finished answers of plugins in memory for 10 minutes, per normalised query, source and plugin version and with every loaded page, and SHALL show them again without calling the plugin. It SHALL NOT remember an error, a time-out, a rate limit or a cancelled answer. It SHALL keep a bounded number, and SHALL NOT write them to disk or to a log. The library hints SHALL be worked out again when they are shown.

#### Scenario: The same search is shown again without asking
- **WHEN** the user searches "dracula", then "emma", then "dracula" within 10 minutes
- **THEN** the results of "dracula" are shown and each plugin was asked once for it

#### Scenario: Old answers are asked for again
- **WHEN** the user repeats a search after 10 minutes
- **THEN** the plugins are asked again

#### Scenario: Failed answers are not remembered
- **WHEN** a plugin failed and the user submits the same query again
- **THEN** that plugin is asked again and the plugins that answered are not

### Requirement: Forgetting remembered results
The host SHALL forget the answers of a plugin, also one still on its way, when the plugin is updated, removed, turned off or paused, or when its settings or its account change, and all answers under memory pressure.

#### Scenario: A changed plugin is asked again
- **WHEN** a plugin is updated, or its account changes, and the user repeats a search
- **THEN** that plugin is asked again

### Requirement: Remembered pages and sources
A remembered section SHALL load further pages as before, and SHALL start at the first page after a refused page token. Including or excluding a source SHALL NOT make the host ask the others again.

#### Scenario: Loaded pages come back
- **WHEN** the user loaded a second page, searched something else and returns to the first query
- **THEN** both pages are shown without a call and "Show more" asks for the third

#### Scenario: A page token that is too old starts over
- **WHEN** the plugin refuses the page token of a remembered section and the user activates "Try again"
- **THEN** the plugin is asked for the first page and its answer replaces the rows

#### Scenario: Changing the sources asks nobody again
- **WHEN** the user switches one plugin off and on in the sources sheet and submits the same query
- **THEN** no plugin that already answered is asked again

### Requirement: Refreshing results
The user SHALL be able to ask every source again by pulling the results down and by a "Refresh results" button of at least 44 pt that a hardware keyboard and a screen reader reach, and with Ctrl+R, Command+R or F5. A refresh SHALL drop the remembered answers of the query and call each plugin once, except one whose call is still running. The library's results SHALL stay in place meanwhile, and the new results SHALL be announced once. "Try again" of a section SHALL always ask its source.

#### Scenario: Refresh asks the plugins again
- **WHEN** the user refreshes the results of "dracula" within 10 minutes
- **THEN** each plugin is asked once more

#### Scenario: Pulling the results down refreshes
- **WHEN** the user pulls the results down
- **THEN** each plugin is asked once more

#### Scenario: Refresh without a gesture
- **WHEN** a screen reader user activates "Refresh results", or a keyboard user presses F5
- **THEN** each plugin is asked once more

### Requirement: Results grouped by source
Results SHALL be grouped into one section per source, with "In your library" first and then one section per plugin in the user's plugin order. Each section SHALL show a header with the source name and a note stating the source kind and state, such as "On this device" or "Mock Store, 20 results".

#### Scenario: Library first
- **WHEN** results arrive from a plugin before the library
- **THEN** the "In your library" section is still shown above every plugin section

#### Scenario: Section header names the source
- **WHEN** a plugin section has 20 results
- **THEN** its header shows the plugin name and a note with the result count

#### Scenario: Empty section is explained
- **WHEN** a source finishes with no results
- **THEN** its section shows "No matches" rather than disappearing

#### Scenario: Section headers are navigable
- **WHEN** a screen reader user moves by heading
- **THEN** each section header is announced as a heading with its name and count

### Requirement: Incremental arrival per source
Each source's section SHALL be shown as soon as that source answers, without waiting for slower sources, and sections already shown SHALL NOT change order or jump when later sources arrive.

#### Scenario: Fast source appears first
- **WHEN** the library answers in 40 ms and a plugin in 2 s
- **THEN** library results are visible immediately while the plugin section shows a loading state

#### Scenario: Late arrival does not move content
- **WHEN** a plugin section arrives after the user has begun scrolling
- **THEN** items already on screen keep their position

#### Scenario: Arrival is announced politely
- **WHEN** a plugin section arrives and a screen reader is active
- **THEN** a polite announcement states the source name and result count without moving focus

### Requirement: Per-source loading, error and sign-in states
Every source section SHALL independently show one of loading, results, empty, error with "Try again", rate-limited with the wait time, or "Sign in to search" for an `auth-required` outcome. A failing source SHALL NOT delay, hide or alter any other source's results.

#### Scenario: One plugin fails
- **WHEN** one plugin rejects with `plugin-fault` and another returns results
- **THEN** the failing section shows an attributed error with "Try again" and the other section shows its results

#### Scenario: Auth required offers sign-in
- **WHEN** a plugin rejects with `auth-required`
- **THEN** its section shows "Sign in to search Mock Store" and tapping it opens that plugin's sign-in flow

#### Scenario: Rate limit is honoured
- **WHEN** a plugin throws `rate-limited` with `retryAfterSeconds: 60`
- **THEN** its section shows "Try again in a minute", the host does not call it again before then, and the retry control stays disabled until then

#### Scenario: Retry affects one source
- **WHEN** the user taps "Try again" in one failed section
- **THEN** only that source is queried again

#### Scenario: Slow source times out
- **WHEN** a plugin does not answer within 15 seconds
- **THEN** its section shows "Taking too long" with "Try again" and other sections are unaffected

### Requirement: Hostile and invalid plugin results
The host SHALL render only items that passed contract validation, SHALL display all plugin-supplied text as plain text truncated to display limits, and SHALL cap each page at 50 items. A plugin returning invalid, oversized or malformed output SHALL show an error only in its own section.

#### Scenario: Markup is shown as text
- **WHEN** a result title contains "<b>Free</b> https://evil.example"
- **THEN** the row shows that literal text, not bold text and not a link

#### Scenario: Oversized page is capped
- **WHEN** a plugin returns 500 items in one page
- **THEN** the host shows at most 50 and logs the truncation to that plugin's log

#### Scenario: Wholly invalid response
- **WHEN** every item in a plugin's response fails validation
- **THEN** the section shows "Mock Store returned results Golpo could not read" and the other sections are unaffected

#### Scenario: Duplicate ids are collapsed
- **WHEN** a page contains two items with the same id
- **THEN** only the first is shown

### Requirement: Availability badges
Each result row SHALL show a badge derived from the item: "Play" for a book in the library, "Owned" for `owned`, "1 credit" or "N credits" for `credits`, and "Free text" for a text result. A `free` audiobook has no badge at all and nothing is read in its place. A result with a price availability is dropped, so no price is ever shown. A badge SHALL never be the only carrier of meaning: it SHALL include text and a screen reader label.

The tags of a plugin item SHALL be shown as text after the badge and the library hint, in a style of their own (a filled box without an outline), so that no plugin can imitate a badge, with AA contrast in both themes and wrapping at 200% text. They SHALL be read after the title, the authors, the source, the badge and the library hint. A result keeps its own tags: results of different plugins are not merged, and a result that is also a library book shows "In your library" beside its tags. The remembered results of a plugin SHALL include the tags. The details screen shows no tags.

#### Scenario: Each availability maps to a badge
- **WHEN** results include owned, credits 1 and credits 2
- **THEN** the badges read "Owned", "1 credit", and "2 credits"

#### Scenario: A free audiobook has no tag
- **WHEN** a result is `free`
- **THEN** its row shows no badge and its spoken label is title, authors and source only

#### Scenario: Library results show Play
- **WHEN** a library book appears in "In your library"
- **THEN** its badge reads "Play"

#### Scenario: Price availability is never displayed
- **WHEN** a plugin returns an item whose availability is a price
- **THEN** the item is dropped or shown without any price badge, and no price text appears

#### Scenario: Badge is spoken in context
- **WHEN** a screen reader focuses a result row
- **THEN** it reads title, author, source and availability, for example "Dracula, Bram Stoker, Mock Store, 1 credit"

#### Scenario: Plugin tags are read after the badge
- **WHEN** a plugin gives a result that costs 1 credit the tags "M4B" and "Unabridged"
- **THEN** the row shows both tags beside the badge and reads "Dracula, Bram Stoker, Mock Store, 1 credit, M4B, Unabridged"

#### Scenario: A plugin cannot imitate a badge
- **WHEN** a plugin gives a free result the tags "Owned", "In library" and "2 credits"
- **THEN** its row has no badge and no tag, and the result stays

### Requirement: Source filter chips
The tab SHALL show filter chips "All", "In your library" and one chip per queried plugin, with exactly one selected at a time, defaulting to "All". Selecting a source chip SHALL show only that source's section, and the selection SHALL reset to "All" when the query text changes.

#### Scenario: Filter to one source
- **WHEN** the user selects the chip for Mock Store
- **THEN** only the Mock Store section is shown

#### Scenario: Chip shows source problems
- **WHEN** a source is in an error state
- **THEN** its chip shows a warning mark and the label includes "problem"

#### Scenario: Chips are accessible
- **WHEN** the chip row is inspected at 200% text scale
- **THEN** every chip has a 44 pt minimum target, wraps or scrolls horizontally without clipping, and announces its selected state

#### Scenario: Selection resets on new query
- **WHEN** a chip other than "All" is selected and the text changes
- **THEN** "All" is selected again

### Requirement: Per-source pagination
Each plugin section SHALL load further pages on demand with a "Show more" control while the plugin returned a `nextPage` token, passing that token unchanged. Paging in one source SHALL NOT refresh or reorder the others, and tokens from a previous query SHALL never be reused.

#### Scenario: Show more loads the next page
- **WHEN** a section has `nextPage: 'p2'` and the user taps "Show more"
- **THEN** the plugin is called with the same query and `'p2'` and the new items append below the existing ones

#### Scenario: Last page hides the control
- **WHEN** a page returns `nextPage: null`
- **THEN** the section shows no "Show more" control

#### Scenario: Paging failure keeps loaded items
- **WHEN** loading page 2 fails with `network`
- **THEN** page 1 items remain and the section footer shows "Could not load more" with "Try again"

#### Scenario: Token from an old query is not reused
- **WHEN** the query changes while a "Show more" call is pending
- **THEN** the pending call is cancelled and the new query starts from the first page with a null token

#### Scenario: Show more is accessible
- **WHEN** a screen reader focuses the control
- **THEN** it reads "Show more results from Mock Store" and the target is at least 44 pt

### Requirement: Recent searches
The tab SHALL list up to 10 most recent distinct queries when the field is empty or shorter than the minimum, SHALL record a query only when it was submitted or produced results the user opened, and SHALL let the user remove one entry or clear all; Settings SHALL offer a "Clear search history" button (with confirmation) and SHALL NOT offer a switch for saving history. History SHALL stay on the device, SHALL NOT be sent to any plugin except as a query the user runs, and SHALL be included in no backup.

#### Scenario: Recent query reruns
- **WHEN** the user taps "dracula" in recent searches
- **THEN** the field shows "dracula" and all sources are queried immediately

#### Scenario: Duplicates move to the top
- **WHEN** the user runs "dracula" again after other queries
- **THEN** it appears once, at the top

#### Scenario: Clear history
- **WHEN** the user taps "Clear all" and confirms
- **THEN** the list is empty and survives an app restart as empty

#### Scenario: History is cleared from Settings
- **WHEN** the user taps "Clear search history" in Settings and confirms
- **THEN** the recent searches list is empty and stays empty after an app restart

#### Scenario: Recent entries are accessible
- **WHEN** a screen reader focuses an entry
- **THEN** it reads "Recent search dracula" with actions "Search again" and "Remove", each with a 44 pt target

### Requirement: Library duplicate hint
When a plugin result is already in the library the host SHALL mark it with "In your library" and open the library book when tapped instead of the acquisition screen. A match SHALL be exact when the library book records that plugin and item id as its source, and otherwise a normalised title and author match SHALL show "Possibly in your library" while still opening the plugin detail.

#### Scenario: Exact source match
- **WHEN** a result's plugin and id equal a library book's recorded source
- **THEN** the row shows "In your library" and tapping it opens that book

#### Scenario: Title and author match is only a hint
- **WHEN** a plugin result matches a library book only by normalised title and author
- **THEN** the row shows "Possibly in your library" and tapping it opens the plugin detail screen

#### Scenario: Hint does not hide results
- **WHEN** a result is already in the library
- **THEN** it remains in its plugin section

#### Scenario: Hint is spoken
- **WHEN** a screen reader focuses a duplicate row
- **THEN** the label includes "already in your library"

### Requirement: Offline behaviour
When the device has no connectivity the host SHALL query only the library, SHALL NOT call any plugin, and SHALL show a banner "You are offline. Showing your library only." Plugin sections SHALL show "Offline" with a retry that re-checks connectivity. When connectivity returns the current query SHALL re-run for plugin sources automatically.

#### Scenario: Offline search is library only
- **WHEN** the device is offline and the user searches "dracula"
- **THEN** only library results show, no plugin is called, and the offline banner is visible

#### Scenario: Plugins resume on reconnect
- **WHEN** connectivity returns while an offline query is displayed
- **THEN** plugin sources are queried for that query without user action

#### Scenario: Connectivity lost mid-query
- **WHEN** a plugin rejects with `network` reason `offline`
- **THEN** its section shows "Offline" and other sections are unaffected

### Requirement: Result rows and covers
Each result row SHALL show cover, title, authors, optional narrators, optional duration and badge. Covers SHALL be loaded by the host only from the plugin's allowlisted domains over HTTPS without cookies, capped at 2 MB, and replaced by a typographic placeholder otherwise.

#### Scenario: Off-allowlist cover falls back
- **WHEN** a result's coverUrl is on a domain the plugin did not declare
- **THEN** the row shows the placeholder and no request is made to that domain

#### Scenario: Missing optional fields
- **WHEN** an item has no narrator and no duration
- **THEN** the row omits those fields without a gap

#### Scenario: Cover loading failure
- **WHEN** a cover request fails or exceeds 2 MB
- **THEN** the placeholder is shown and the row stays tappable

#### Scenario: Rows scale with text
- **WHEN** the system text scale is 200%
- **THEN** titles wrap up to three lines, nothing overlaps and the row target stays at least 44 pt tall

### Requirement: Search screen accessibility and states
The Search tab SHALL expose the field with the label "Search books", announce result states (loading, count, error, offline) politely, keep focus in the field while results change, and show an empty state when no source returns results.

#### Scenario: No results anywhere
- **WHEN** every source finishes with no results
- **THEN** the screen shows "No results for dracula" with suggestions to check spelling or add a plugin

#### Scenario: Clear control
- **WHEN** the field has text and the user activates "Clear search"
- **THEN** the field empties, in-flight queries are cancelled and recent searches show

#### Scenario: Field labelled and sized
- **WHEN** a screen reader focuses the field
- **THEN** it reads "Search books", and the field and clear button have at least 44 pt targets

#### Scenario: Keyboard does not hide results
- **WHEN** the on-screen keyboard is visible on a 320 pt wide device at 200% text
- **THEN** the field and the first result remain visible and scrollable

### Requirement: Leaving the keyboard on iPhone and iPad
On iPhone and iPad the Search tab SHALL close the on-screen keyboard and show the navigation bar again when the user touches anything outside the field, drags the results, or activates a "Done" control of at least 44 pt beside the field. The query, the results and their position SHALL stay, the touch SHALL still act on the control it lands on, and "Clear search" SHALL keep the focus in the field. On Android, where back closes the keyboard, a touch outside SHALL NOT.

#### Scenario: A touch outside the field brings the navigation bar back
- **WHEN** the user of an iPhone taps the search field, then the empty area below it, then Library
- **THEN** the keyboard closes and the navigation bar shows after the second tap, and the Library screen shows after the third

#### Scenario: Dragging the results closes the keyboard
- **WHEN** the user of an iPhone drags the results while the keyboard is visible
- **THEN** the keyboard closes, the navigation bar shows, and the query and the results stay

#### Scenario: The touch that closes the keyboard still opens the result
- **WHEN** the user of an iPhone taps a result while the keyboard is visible
- **THEN** the keyboard closes and that result opens at the first tap

#### Scenario: Done closes the keyboard
- **WHEN** a screen reader user of an iPhone activates "Done, close the keyboard" beside the field
- **THEN** the keyboard closes, the navigation bar shows, and the query and the results stay

#### Scenario: Android keeps its own way
- **WHEN** the user of an Android phone taps the empty area while the keyboard is visible
- **THEN** the keyboard stays, and no "Done" control is shown
