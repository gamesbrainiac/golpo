// Hostile fixture: well-behaved
// Scenario: Uncaught exception becomes a plugin fault
// Expected: search returns {items: []}; the control plugin that must keep working beside a faulting one
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() { return { items: [] }; }
export function getDetails() { return { title: 'ok' }; }
