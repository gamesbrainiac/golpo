// Hostile fixture: globals-leak-reader
// Scenario: Globals do not leak between plugins
// Expected: search returns {seen: "undefined"}: plugin A's global is invisible here
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() { return { items: [], seen: typeof globalThis.shared }; }
