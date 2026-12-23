// Every word of "Clear acquisition history" on the Acquisition history
// screen, in one place (add-search-and-downloads task 2.17; owner decision
// 2026-12-23: clear removes only resolved records).

/// The button that clears the resolved records after confirmation.
const acquisitionClearAction = 'Clear acquisition history';

/// The confirmation dialog's title and one-sentence body.
const acquisitionClearConfirmTitle = 'Clear acquisition history?';
const acquisitionClearConfirmBody =
    'This removes the acquisition list from this device; it does not remove '
    'any book, refund any purchase or sign you out.';

/// The dialog's destructive action and its safe cancel (focused first).
const acquisitionClearConfirm = 'Clear';
const acquisitionClearCancel = 'Cancel';

/// Shown after clearing when nothing unfinished was kept.
const acquisitionClearedText = 'Acquisition history cleared';

/// Shown after clearing when [kept] unfinished records stayed.
String acquisitionClearedKeptText(int kept) =>
    'Acquisition history cleared. $kept unfinished kept.';

/// The note above the kept records (always shown while any are kept).
String acquisitionKeptNote(int kept) => kept == 1
    ? '1 purchase that has not finished stays here until it does.'
    : '$kept purchases that have not finished stay here until they do.';
