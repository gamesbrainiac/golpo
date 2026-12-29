# Spec Delta

## Purpose

Defines how the Library tab shows and manages books and folders: listing, nesting, sorting, filtering, search, editing, deletion, multi-select and the highlighted book.

## ADDED Requirements

### Requirement: Library list of books and folders
The system SHALL show books and folders in the Library tab as a grid of tiles (called rows in the scenarios), at least two across at the default text size, each with a large cover, a progress bar with the status, the title in full, author and source label.

#### Scenario: Book row content
- **GIVEN** a book "Dune" by "Frank Herbert" from source "local" at 42% progress
- **WHEN** the library is shown
- **THEN** its row shows the cover, "Dune", "Frank Herbert", "local" and "42%"

#### Scenario: A long title is shown in full
- **GIVEN** the book "Around the World in Eighty Days" in a column that is too narrow for the title on one line
- **WHEN** the library is shown
- **THEN** the title wraps and is not cut, and its tile is as high as the title needs

#### Scenario: Fallback cover
- **WHEN** a book has no cover image
- **THEN** a typographic cover built from the title initials is shown in the theme colours

#### Scenario: Folder row
- **WHEN** a folder contains four books
- **THEN** its row shows the folder name and the count of items

#### Scenario: Folder tile shows what is in it
- **GIVEN** the folder "Sci-fi" holds a folder and four books
- **WHEN** the library is shown
- **THEN** its tile shows its first four children in their order: a folder symbol for the folder and the covers of three books

#### Scenario: Empty folder tile
- **WHEN** a folder holds nothing
- **THEN** its tile shows the plain folder symbol

#### Scenario: Row accessibility
- **WHEN** a screen reader focuses a book row
- **THEN** it reads title, author, progress and source, the row is at least 44pt high, and layout holds at 200% text scale

### Requirement: Empty state
The system SHALL show an empty state with an add action when the library has no books.

#### Scenario: First launch
- **WHEN** the library is opened with no books
- **THEN** an empty state explains how to add books and offers the add action

#### Scenario: Empty folder
- **WHEN** the user opens a folder with no items
- **THEN** a folder-specific empty state is shown

### Requirement: Nested folders
The system SHALL support folders that contain books and other folders to any depth, with navigation back to the parent.

#### Scenario: Create a folder
- **WHEN** the user creates a folder named "Sci-fi"
- **THEN** an empty folder "Sci-fi" appears in the current level

#### Scenario: Navigate into nested folder
- **WHEN** the user opens "Sci-fi" and then its subfolder "Classics"
- **THEN** the title bar shows the path and the back control returns one level

#### Scenario: Folder name conflict
- **WHEN** the user names a folder the same as a sibling
- **THEN** the system rejects the name and asks for a different one

### Requirement: Move and reorder items
The system SHALL let users move books and folders between folders and reorder them manually.

#### Scenario: Move into a folder
- **WHEN** the user moves a book into "Sci-fi"
- **THEN** the book leaves the current level and appears inside "Sci-fi"

#### Scenario: Prevent a cycle
- **WHEN** the user tries to move a folder into its own descendant
- **THEN** the move is refused with a message

#### Scenario: Manual reorder
- **GIVEN** sort is set to manual
- **WHEN** the user drags a book into the gap before another
- **THEN** the new order persists

#### Scenario: Reorder without drag
- **WHEN** a screen reader user opens the item actions
- **THEN** "Move up" and "Move down" actions are available

### Requirement: Group by dragging
The system SHALL let users group books and folders by dragging one tile onto another, in the Library root and inside every folder, in every sort order.

Holding a tile SHALL lift it: its cover follows the finger and its place stays faded. In manual order the drag handle SHALL lift it at once. Holding a tile and letting go without moving SHALL start selection mode. What letting go does SHALL follow from where the finger is, and SHALL be shown before letting go:

- **On another tile**: an outline in the accent colour and the words "Group these two" on a book or "Add to <name>" on a folder. On a book, a new folder at the place of that book SHALL hold both, that book first; on a folder the dragged item SHALL go into it, at its end. A folder SHALL never go into itself or into what it contains. On the folder an item is in already the words are "Already in <name>", without an outline, and nothing happens.
- **In the gap between two tiles**, in manual order only: a line in the gap; the tile moves there. The gap SHALL be at least 48 points for the finger: the 20 points between two tiles side by side and 16 points of each of them, or, in a single column, the 24 points between two tiles and 12 points of each. The rest of the tile groups, at least 110 points across on a phone with two columns. In other sort orders the whole tile groups and the gaps do nothing.
- **On its own place or outside the shelf**: nothing.

The shelf SHALL scroll while a tile is held within 80 points of its upper or lower edge.

The new folder SHALL be called "New folder", or "New folder 2" and so on when a folder there has that name. A message SHALL name what happened and offer Undo for 8 seconds (longer for a screen reader), which restores every place and order and removes the folder that was made. Grouping, adding and undoing SHALL each be one transaction that changes nothing when it fails or is refused. Undo SHALL be refused with a message when an item was moved on since.

The highlighted tile at the Library root can be dragged and dropped on; the book moves and the tile stays first. When its book is in another folder, dropping a tile on it SHALL take the book out of that folder into the new one, which is made at the root at the place of the dragged tile. The highlighted tile SHALL go into no gap, because its tile stands first in every order.

There SHALL be no dragging in search results, in filter results and in selection mode.

#### Scenario: Group two books
- **GIVEN** the Library root holds "Anna", "Dune" and "Emma" in this order
- **WHEN** the user drags the tile of "Emma" onto the middle of the tile of "Anna"
- **THEN** a folder "New folder" at the place of "Anna" holds "Anna" and "Emma", and a message says so

#### Scenario: The shelf says what letting go will do
- **GIVEN** manual order
- **WHEN** the user holds a tile over the middle of a book, over the middle of a folder and over a gap
- **THEN** the book says "Group these two", the folder says "Add to" and its name, and the gap shows a line and no words

#### Scenario: Add a book to a folder
- **WHEN** the user drags a book onto the middle of a folder
- **THEN** the book is the last item in the folder and a message says so

#### Scenario: Add a folder to a folder
- **WHEN** the user drags a folder onto the middle of another folder
- **THEN** the first folder is inside the second with everything it holds

#### Scenario: Group a folder with a book
- **WHEN** the user drags a folder onto the middle of a book
- **THEN** a new folder at the place of the book holds the book and the folder

#### Scenario: The gap reorders and the middle groups
- **GIVEN** manual order
- **WHEN** the user drags a tile by its handle into the gap before another tile
- **THEN** the tile stands there and no folder is made

#### Scenario: Only grouping in another sort order
- **GIVEN** the library is sorted by title
- **WHEN** the user holds a tile over a gap
- **THEN** no line shows and letting go changes nothing

#### Scenario: The name of a new folder is taken
- **GIVEN** the Library root has a folder "New folder"
- **WHEN** the user groups two books there
- **THEN** the new folder is called "New folder 2"

#### Scenario: Refused because of a folder name
- **GIVEN** the folder "Series" holds a folder "Classics" and the Library root holds another folder "Classics"
- **WHEN** the user drags that one onto the middle of "Series"
- **THEN** a message says that a folder of that name is there already and nothing changed

#### Scenario: Undo a grouping
- **GIVEN** the user has grouped two books
- **WHEN** the user taps "Undo" in the message
- **THEN** both are back in their places in the same order and the new folder is gone

#### Scenario: A grouping that fails changes nothing
- **WHEN** storing a grouping or its undo fails half way
- **THEN** the library is exactly as it was before

#### Scenario: Hold without moving
- **WHEN** the user holds a tile and lets go without moving
- **THEN** selection mode starts with that tile selected and nothing moved

#### Scenario: Drop on the highlighted tile
- **GIVEN** the highlighted book stands first at the Library root and is in the folder "Sci-fi"
- **WHEN** the user drags another book onto it
- **THEN** a new folder at the Library root holds both, the highlighted tile still stands first, and "Sci-fi" no longer holds the book

#### Scenario: Drag the highlighted tile
- **GIVEN** the highlighted book stands first at the Library root
- **WHEN** the user drags it onto the middle of a folder
- **THEN** the folder holds the book and its tile still stands first

#### Scenario: No dragging in filter results
- **GIVEN** the library shows only books that are not started
- **WHEN** the user holds a book and moves it onto another
- **THEN** nothing is grouped

### Requirement: Group without dragging
The list of folders of "Move to", for one item and for several selected ones, SHALL begin with "New folder". It asks for a name and moves the items into a new folder of that name, in one transaction, at the place of the first of them; a name that a folder there has already is refused in the dialog, which stays open. The result SHALL be announced and offers Undo as after dragging. So a screen reader, a keyboard and a switch can do what dragging does.

#### Scenario: Move an item to a new folder
- **WHEN** the user opens "Move to" for a book, chooses "New folder" and enters "Holiday"
- **THEN** a folder "Holiday" at the place of the book holds it, and the result is announced

#### Scenario: Move several items to a new folder
- **GIVEN** three books are selected
- **WHEN** the user chooses "Move", then "New folder", and enters "Holiday"
- **THEN** the folder "Holiday" holds the three books and selection mode ends

#### Scenario: A taken name for a new folder
- **WHEN** the user enters a name that a folder on that level has already
- **THEN** the dialog asks for a different one and nothing moves

### Requirement: Create a bound book from several files
The system SHALL let users combine selected books into one multi-part bound book and unbind it again.

#### Scenario: Bind three books
- **WHEN** the user selects three books and chooses "Bind"
- **THEN** one book appears with the three as ordered parts and the originals are removed from the list

#### Scenario: Name the bound book
- **WHEN** binding starts
- **THEN** the user is asked for a title, defaulting to the first book title

#### Scenario: Unbind
- **WHEN** the user unbinds a bound book
- **THEN** its parts return as separate books with their own metadata

### Requirement: Sort the library
The system SHALL sort by title, author, recently played, recently added or manual order, and remember the choice.

#### Scenario: Sort by author
- **WHEN** the user picks sort by author
- **THEN** items are ordered by author, ties broken by title

#### Scenario: Recently played
- **WHEN** the user picks recently played
- **THEN** books played most recently are first and never-played books follow

#### Scenario: Sort persists
- **WHEN** the app is restarted
- **THEN** the last chosen sort is still applied

#### Scenario: Sort control accessibility
- **WHEN** a screen reader focuses the sort control
- **THEN** it announces the current sort and the control is at least 44pt

### Requirement: Filter by listening status
The system SHALL filter the list by all, in progress, not started or finished.

#### Scenario: In progress filter
- **WHEN** the user selects "In progress"
- **THEN** only books with progress above 0% and below 100% are listed

#### Scenario: Not started filter
- **WHEN** the user selects "Not started"
- **THEN** only books with no listening progress are listed

#### Scenario: Filter with no matches
- **WHEN** a filter matches nothing
- **THEN** a message says no books match and offers to clear the filter

### Requirement: Search the library
The system SHALL search titles, authors and folder names as the user types, across all folders.

#### Scenario: Match by title
- **WHEN** the user types "dun"
- **THEN** books whose title contains "dun", ignoring case and diacritics, are listed with their folder path

#### Scenario: Match by author
- **WHEN** the user types "herbert"
- **THEN** books by an author containing "herbert" are listed

#### Scenario: No results
- **WHEN** the search matches nothing
- **THEN** a no-results message is shown

#### Scenario: Clear search
- **WHEN** the user clears the search field
- **THEN** the previous level and sort are restored

### Requirement: Mark finished and reset progress
The system SHALL let users mark a book finished or unfinished and reset its progress to the start.

#### Scenario: Mark finished
- **WHEN** the user marks a book finished
- **THEN** it shows 100% and appears under the "Finished" filter

#### Scenario: Mark unfinished
- **WHEN** the user marks a finished book unfinished
- **THEN** its position before finishing is restored

#### Scenario: Reset progress with confirmation
- **WHEN** the user chooses reset progress and confirms
- **THEN** the book shows 0% and "Not started"

#### Scenario: Cancel reset
- **WHEN** the user cancels the reset confirmation
- **THEN** progress is unchanged

### Requirement: Rename and edit metadata and cover
The system SHALL let users edit title, author and cover of a book or folder, without altering the audio files.

#### Scenario: Rename
- **WHEN** the user changes the title to "Dune (1965)"
- **THEN** the row and search use the new title and the audio file is untouched

#### Scenario: Replace the cover
- **WHEN** the user picks an image as cover
- **THEN** the book shows it, scaled to a bounded size

#### Scenario: Remove custom cover
- **WHEN** the user removes a custom cover
- **THEN** the embedded cover or the typographic fallback is shown

#### Scenario: Empty title rejected
- **WHEN** the user saves an empty title
- **THEN** the save is refused and the title field shows an error

### Requirement: Delete books and folders
The system SHALL delete books and folders after confirmation. For a book whose audio Golpo copied into its storage, the audio files SHALL be removed from the device. For a linked book, Golpo SHALL remove the book from the library and release its access to the file, and SHALL NOT delete the user's file; the confirmation says so. A book that is loaded in the player SHALL be unloaded first.

#### Scenario: Delete a copied book and its files
- **WHEN** the user deletes a book whose audio Golpo copied and confirms
- **THEN** the book, its progress, its feature data such as bookmarks and its audio files are removed and storage is freed

#### Scenario: Delete the book that is playing
- **GIVEN** the book is loaded in the player
- **WHEN** the user deletes it
- **THEN** playback stops and the player unloads before the files are removed

#### Scenario: Delete a folder
- **WHEN** the user deletes a folder holding three books
- **THEN** the confirmation states the number of books affected before anything is removed

#### Scenario: Cancel
- **WHEN** the user dismisses the confirmation
- **THEN** nothing is deleted

#### Scenario: Delete failure
- **WHEN** a file cannot be removed
- **THEN** the book stays in the list and the user sees an error naming it

#### Scenario: Delete a linked book keeps the file
- **GIVEN** the library holds a linked book
- **WHEN** the user deletes it and confirms
- **THEN** the book, its progress and its feature data are removed, Golpo no longer holds access to its file and the file is still on the device

#### Scenario: Delete confirmation for a linked book
- **WHEN** the user chooses delete for a linked book
- **THEN** the confirmation says the book is removed from Golpo only and the audio file stays on the device, and the confirm button's screen reader label says the same

#### Scenario: Delete a folder with linked and copied books
- **GIVEN** a folder holds one linked book and one copied book
- **WHEN** the user deletes the folder and confirms
- **THEN** the copied book's audio file is removed and the linked book's file is still on the device

### Requirement: Multi-select actions
The system SHALL support selecting several items and applying move, bind, mark finished, or delete to them at once.

#### Scenario: Enter selection mode
- **WHEN** the user long-presses a row
- **THEN** selection mode starts with that row selected and the count is shown

#### Scenario: Bulk mark finished
- **WHEN** three books are selected and the user chooses "Mark finished"
- **THEN** all three show 100%

#### Scenario: Selection accessibility
- **WHEN** a screen reader focuses a row in selection mode
- **THEN** it announces "selected" or "not selected" and exposes a select action

### Requirement: Highlighted book
The system SHALL highlight one book in the library with a background colour of its own: the book loaded in the player, else the most recently played unfinished book. A book in the player that is finished and silent, or that the library does not have, SHALL give way to the most recently played unfinished one. Without such a book no tile SHALL be highlighted. There SHALL be no separate card for that book.

At the Library root the highlighted tile SHALL come first, before the folders, at the size of every other tile, also when the book is in a folder. It SHALL NOT be repeated in its usual place; every other tile keeps the chosen order, and no tile can be moved before it. It can be grouped (see "Group by dragging"). Inside a folder, in search and filter results and in selection mode the book SHALL keep its usual place and only have the colour.

A sound symbol SHALL stand beside the percentage only while its audio plays, and a screen reader SHALL hear "Playing" or "Continue listening" with the title, so the state never depends on colour alone. The title and the second line SHALL have a contrast of at least 4.5:1 on the background in both themes. A tap SHALL resume the book and open the player.

#### Scenario: Highlighted tile shows the last played book
- **GIVEN** the last played book is "Dune" at 42% and nothing plays
- **WHEN** the library is opened
- **THEN** the highlighted tile shows its cover, title and progress

#### Scenario: Highlighted tile comes first
- **GIVEN** the Library root holds a folder and three books, and the second book was played last
- **WHEN** the library is opened
- **THEN** its tile comes first, before the folder, is not repeated, and the other tiles keep their order

#### Scenario: Highlighted book in a folder
- **GIVEN** a folder holds three books and the second one was played last
- **WHEN** the user opens the folder
- **THEN** the books keep their usual order and only the second one is highlighted

#### Scenario: Highlighted book in search results
- **GIVEN** the Library root holds three books and the second one was played last
- **WHEN** the user searches for something all three match
- **THEN** the results keep their usual order and only that book is highlighted

#### Scenario: Highlighted book in selection mode
- **GIVEN** the Library root holds a folder and three books, and the second book was played last
- **WHEN** the user starts selection mode
- **THEN** every tile is in its usual place and the book is still highlighted

#### Scenario: Reorder around the highlighted tile
- **GIVEN** manual order, and the highlighted book is in the middle of the order
- **WHEN** the user drags another tile into a gap across its usual place
- **THEN** the stored order is the one the shelf showed, and the highlighted book keeps its place in the middle

#### Scenario: Sound symbol only while playing
- **GIVEN** a book is playing and its tile shows the sound symbol
- **WHEN** the user pauses it
- **THEN** the tile stays highlighted without the sound symbol

#### Scenario: No book to highlight
- **WHEN** no book has been played or the last played is finished
- **THEN** no tile is highlighted

#### Scenario: Last played book deleted
- **WHEN** the last played book is deleted
- **THEN** the next most recently played unfinished book is highlighted, or none

#### Scenario: Highlighted tile resumes playback
- **WHEN** the user taps the highlighted tile
- **THEN** the player is asked to play that book from its saved position and opens

#### Scenario: Highlighted tile labelled
- **WHEN** a screen reader focuses the highlighted tile
- **THEN** it announces "Continue listening: Dune", or "Playing: Dune" while it plays, and the tile is at least 48pt high and wide

### Requirement: Storage used per book
The system SHALL show the disk space used by each book and the total used by the library.

#### Scenario: Per book size
- **WHEN** the user opens a book's details
- **THEN** its size on disk is shown in MB or GB

#### Scenario: Total usage
- **WHEN** the user opens library storage details
- **THEN** the total and a list of books by size, largest first, are shown

#### Scenario: Linked books are counted apart
- **WHEN** the user opens library storage details and some books are linked
- **THEN** linked books are listed as stored in the user's files and are not counted in the space Golpo uses

#### Scenario: Sizes are available offline
- **GIVEN** the device is offline
- **WHEN** storage details are opened
- **THEN** sizes are shown without any network call

### Requirement: Open a book for listening
The system SHALL ask the player to open a book when the user taps its row, through a launcher interface the playback feature implements, and SHALL show the book as unavailable for play while its files are missing.

#### Scenario: Tap a book
- **WHEN** the user taps a book row
- **THEN** the player opens on that book at its saved position

#### Scenario: Tap a book with missing files
- **WHEN** the user taps a book whose file is missing
- **THEN** the missing-file recovery choices are offered and the player does not open

### Requirement: Landscape layouts
The Library tab, folder navigation, selection mode, import progress, summary and duplicate dialogs and edit screens SHALL support portrait and landscape on phones and tablets, using the leading navigation rail and a multi-column list in landscape, without losing scroll position, selection or an import in progress.

#### Scenario: Rotate the library
- **GIVEN** a phone shows a folder with some rows selected
- **WHEN** the phone is rotated to landscape
- **THEN** the list uses columns beside the rail, the selection and scroll position are kept

#### Scenario: Dialogs in landscape
- **GIVEN** a phone in landscape at 200% text scale
- **WHEN** the duplicate dialog opens
- **THEN** its content scrolls and its buttons stay reachable
