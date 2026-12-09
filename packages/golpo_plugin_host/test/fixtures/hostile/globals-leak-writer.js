// Hostile fixture: globals-leak-writer
// Scenario: Globals do not leak between plugins
// Expected: search returns normally; the global exists only in this plugin runtime
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
globalThis.shared = 42;
export function search() { return { items: [], wrote: globalThis.shared }; }
