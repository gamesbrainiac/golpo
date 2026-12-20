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
