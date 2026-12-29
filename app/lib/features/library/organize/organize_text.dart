// Every word the move and reorder actions show or announce, in one place.

/// Label of the menu entry (and screen reader action) that opens the picker.
const moveToText = 'Move to…';

/// Spoken label of the same entry for [title].
String moveToLabel(String title) => 'Move $title to a folder';

/// The order actions, as menu text.
const moveUpText = 'Move up';
const moveDownText = 'Move down';
const moveToTopText = 'Move to top';
const moveToBottomText = 'Move to bottom';

/// Spoken label of an order action for [title].
String orderActionLabel(String text, String title) => '$text, $title';

/// What a screen reader is told after an item moved to [position] of [total].
String movedToPositionText(String title, int position, int total) =>
    'Moved $title to position $position of $total';

/// Shown in place of the order actions when the list is not in manual order.
const reorderHintText = 'To reorder, choose Manual order in Sort';

/// Title of the folder picker.
String moveSheetTitle(String title) => 'Move "$title" to';

/// The top level of the library, as a target.
const libraryRootText = 'Library';

/// Marks where the item is now.
const currentLocationText = 'Current location';

/// Why a target is disabled.
const targetIsItselfText = 'This is the folder you are moving';
const targetInsideItselfText = 'Inside the folder you are moving';

/// Closes the picker.
const moveCancelText = 'Cancel';

/// Handle of a row in manual order.
String dragHandleLabel(String title) => 'Reorder $title';

/// Confirmation after a move.
String movedToFolderText(String title, String? folderTitle) =>
    folderTitle == null
    ? 'Moved "$title" to Library'
    : 'Moved "$title" to "$folderTitle"';

/// Refusals, by cause.
const moveCycleText =
    'A folder cannot be moved into itself or into a folder inside it.';
String moveNameConflictText(String title) =>
    'A folder named "$title" already exists there. Rename one of them first.';
const moveMissingText = 'That item is no longer in your library.';
const moveFailedText = 'Could not move it. Nothing was changed.';
const reorderFailedText = 'Could not change the order. Nothing was changed.';

/// The name of a folder made by dropping one tile on another; a number
/// follows when it is taken.
const newFolderText = 'New folder';

/// What dropping the lifted tile on a book does, on that book.
const groupHintText = 'Group these two';

/// What dropping the lifted tile on the folder [title] does, on that folder.
String addToFolderHint(String title) => 'Add to $title';

/// Why dropping on the folder [title] does nothing.
String alreadyInFolderHint(String title) => 'Already in $title';

/// Confirmation after two tiles were grouped.
String groupedText(String dragged, String target) =>
    '$dragged and $target grouped';

/// Takes back what the message says.
const undoText = 'Undo';

/// After a move was taken back, or could not be.
const undoneText = 'Everything is back in its place';
const undoFailedText = 'Could not undo. Nothing was changed.';
const undoOutdatedText =
    'Could not undo: the library has changed since. Nothing was changed.';

/// The line under "New folder" in the list of folders, for [count] items.
String newFolderHintText(int count) => count == 1
    ? 'Name it, and the item moves in'
    : 'Name it, and the $count items move in';

/// Confirmation after [count] items (or the one called [title]) went into the
/// new folder [folder].
String movedToNewFolderText(int count, String title, String folder) =>
    count == 1
    ? 'Moved "$title" to the new folder "$folder"'
    : 'Moved $count items to the new folder "$folder"';

/// The dialog that asks for the name of a new folder.
const newFolderFieldLabel = 'Folder name';
const newFolderCreateText = 'Create';
const newFolderEmptyText = 'Enter a name.';
const newFolderTooLongText = 'That name is too long.';
const newFolderTakenText =
    'A folder with this name already exists here. Choose a different one.';
